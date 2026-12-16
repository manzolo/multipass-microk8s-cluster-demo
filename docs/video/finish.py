#!/usr/bin/env python3
"""finish.py - from a recorded take to the two published videos (Italian and English).

Usage: finish.py TAKE_DIR [--out DIR]
       finish.py --show TAKE_DIR      print what the voice will say for every line, generate nothing
  TAKE_DIR  a take of rec.mjs (raw.mkv + cues.json), e.g.
            ~/Workspaces/qemu/qemu-iso-lab/artifacts/tour/out/01-vm-create-disk
  --out     where <clip>.it.mp4 and <clip>.en.mp4 go (default: docs/video/out/)

What it does, in order:
  1. voices: every line in both languages with `mbot tts` (cached per line: delete a wav to redo it);
  2. no dead air: finds the stretches where the screen is frozen (ffmpeg freezedetect), outside the
     fast-forwards, and cuts them as long as the line keeps room for its voice (the longer of the
     two languages) plus BREATH seconds - a cut inside a frozen screen is invisible;
  3. tour build.py on the cut take (applies the fast-forwards), then dub.py (voice + subtitles);
  4. background music under the voice, ducked while it speaks (see MUSIC-CREDITS.md).

The engine is the author's recording kit (qemu-iso-lab tools/tour, vms/clips/dub.py): this file
only chains it for this repository. Pronunciation fixes go in spoken.json next to this file.
Exit: 0 ok, 1 a step failed, 2 usage."""
import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
LAB = Path.home() / "Workspaces/qemu/qemu-iso-lab"
MUSIC = LAB / "artifacts/tour/music/satie-gymnopedie-1.ogg"
BREATH = 1.5     # seconds a line keeps after its voice
MARGIN = 0.5     # seconds of a freeze kept on each side of a cut
MUSIC_DB = -9
sys.path.insert(0, str(Path.home() / "Workspaces/qemu/vms/clips"))
import dub  # noqa: E402

sys.path.insert(0, str(LAB / "tools/tour"))
import narrate  # noqa: E402  (only its pronunciation rules: a table tuned by ear over many videos)

PROJECT = json.loads((HERE / "spoken.json").read_text()) if (HERE / "spoken.json").exists() else {}


def say(text: str, lang: str) -> str:
    """What the voice is given: this project's names first (spoken.json), then the tour's rules
    ("file" -> "fàil", acronyms spelled, numbers in words, no full stop read aloud)."""
    for a, b in PROJECT.get(lang, {}).items():
        text = text.replace(a, b)
    return narrate.spoken(text, lang).rstrip(",. ")


dub.spoken = say


def sh(cmd, **kw):
    return subprocess.run([str(c) for c in cmd], check=True, **kw)


def dur(p) -> float:
    return float(sh(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", p],
                    capture_output=True, text=True).stdout)


def mapper(spans):
    """spans: (start, end, kept_fraction) on a timeline -> function old time -> new time."""
    def f(t):
        lost = 0.0
        for a, z, keep in spans:
            if t >= z:
                lost += (z - a) * (1 - keep)
            elif t > a:
                lost += (t - a) * (1 - keep)
        return t - lost
    return f


def voices(meta, vdir: Path) -> dict:
    """Generate the missing lines, return {cue id: longest duration of the two languages}."""
    vdir.mkdir(parents=True, exist_ok=True)
    jobs = []
    for lang in dub.LANGS:
        for c in meta["cues"]:
            wav = vdir / f"{lang}-{c['id']}.wav"
            if not wav.exists():
                jobs.append({"text": say(c[lang], lang), "out": str(wav), "lang": lang})
    if jobs:
        (vdir / "jobs.json").write_text(json.dumps(jobs, ensure_ascii=False, indent=1))
        print(f"voice: {len(jobs)} lines with mbot tts", flush=True)
        sh(["mbot", "tts", "--jobs", vdir / "jobs.json"])
    return {c["id"]: max(dur(vdir / f"{lang}-{c['id']}.wav") for lang in dub.LANGS) for c in meta["cues"]}


def music(src: Path, dst: Path) -> None:
    d = dur(src)
    graph = (f"[0:a]aresample=48000,asplit[v][sc];[1:a]aresample=48000,aformat=channel_layouts=mono,atrim=0:{d:.3f},"
             f"volume={MUSIC_DB}dB,afade=t=in:d=2,afade=t=out:st={max(d - 3, 0):.3f}:d=3[m];"
             f"[m][sc]sidechaincompress=threshold=0.02:ratio=6:attack=30:release=600[md];"
             f"[v][md]amix=inputs=2:normalize=0:dropout_transition=0[a]")
    sh(["ffmpeg", "-loglevel", "error", "-y", "-i", src, "-stream_loop", "-1", "-i", MUSIC, "-filter_complex", graph,
        "-map", "0:v", "-map", "[a]", "-c:v", "copy", "-c:a", "aac", "-b:a", "128k", "-t", f"{d:.3f}",
        "-movflags", "+faststart", dst])
    print(f"ok {dst}  {d:.0f} s")


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return 0 if args else 2
    if args[0] == "--show":                      # what the voice will say, nothing generated
        for c in json.loads((Path(args[1]).expanduser() / "cues.json").read_text())["cues"]:
            for lang in dub.LANGS:
                print(f"{lang} {c['id']}: {say(c[lang], lang)}")
        return 0
    src = Path(args[0]).expanduser().resolve()
    out = HERE / "out"
    if "--out" in args:
        out = Path(args[args.index("--out") + 1]).expanduser().resolve()
    meta = json.loads((src / "cues.json").read_text())
    clip = meta["clip"]
    total = dur(src / "raw.mkv")
    ff = [(f["start"], f["end"], f["factor"]) for f in meta.get("ff", []) if f.get("end")]
    to_cut = mapper([(a, z, 1 / k) for a, z, k in ff])

    tight = src.with_name(src.name + ".tight")      # the take without dead air
    V = src.with_name(src.name + ".voice")          # dub.py's own folder (cut timeline, no ff)
    voice = voices(meta, V / "voice")

    err = subprocess.run(["ffmpeg", "-v", "info", "-i", str(src / "raw.mkv"), "-vf", "scale=400:-1,freezedetect=n=-50dB:d=1.5",
                          "-an", "-f", "null", "-"], capture_output=True, text=True).stderr
    st = [float(x) for x in re.findall(r"freeze_start: ([0-9.]+)", err)]
    en = [float(x) for x in re.findall(r"freeze_end: ([0-9.]+)", err)] + [total]
    freezes = list(zip(st, en))

    def outside_ff(a, z):
        parts = [(a, z)]
        for fa, fz, _ in ff:
            parts = [q for p in parts for q in ((p[0], min(p[1], fa)), (max(p[0], fz), p[1])) if q[1] - q[0] > 0]
        return parts

    cuts = []
    for i, c in enumerate(meta["cues"]):
        s = c["start"]
        e = meta["cues"][i + 1]["start"] if i + 1 < len(meta["cues"]) else total
        room = (to_cut(e) - to_cut(s)) - (voice[c["id"]] + BREATH)
        cand = []
        for a, z in freezes:
            for pa, pz in outside_ff(max(a, s) + MARGIN, min(z, e) - MARGIN):
                if pz - pa > 0.5:
                    cand.append((pa, pz))
        for pa, pz in sorted(cand, key=lambda p: p[0] - p[1]):   # longest first
            if room <= 0.5:
                break
            take = min(pz - pa, room)
            cuts.append((pz - take, pz))      # cut the end of the freeze: its start stays under the voice
            room -= take
    cuts.sort()
    print(f"dead air: {len(cuts)} cuts, {sum(z - a for a, z in cuts):.0f} s of frozen screen out of {total:.0f} s")

    tight.mkdir(exist_ok=True)
    keep = "*".join(f"not(between(t,{a:.3f},{z:.3f}))" for a, z in cuts) or "1"
    # setpts on the take's own frame rate (the studio records at 30 fps): a fixed 25 here
    # stretched the video by 20% and the voice ran ahead of the picture
    sh(["ffmpeg", "-loglevel", "error", "-y", "-i", src / "raw.mkv", "-vf", f"select='{keep}',setpts=N/FRAME_RATE/TB",
        "-an", "-c:v", "libx264", "-preset", "fast", "-crf", "18", "-pix_fmt", "yuv420p", tight / "raw.mkv"])
    to_new = mapper([(a, z, 0.0) for a, z in cuts])
    for c in meta["cues"]:
        c["start"], c["end"] = round(to_new(c["start"]), 2), round(to_new(c["end"]), 2)
    meta["ff"] = [{"start": round(to_new(a), 1), "end": round(to_new(z), 1), "factor": k} for a, z, k in ff]
    (tight / "cues.json").write_text(json.dumps(meta, ensure_ascii=False, indent=1))
    sh(["python3", LAB / "tools/tour/build.py", tight], capture_output=True)

    # dub.py works on the cut timeline and knows nothing about fast-forwards
    link = V / "cut.mkv"
    if link.is_symlink() or link.exists():
        link.unlink()
    link.symlink_to(tight / "cut.mkv")
    to_cut2 = mapper([(f["start"], f["end"], 1 / f["factor"]) for f in meta["ff"]])
    for c in meta["cues"]:
        c["start"], c["end"] = round(to_cut2(c["start"]), 2), round(to_cut2(c["end"]), 2)
    meta["ff"] = []
    (V / "cues.json").write_text(json.dumps(meta, ensure_ascii=False, indent=1))
    for f in V.glob(f"{clip}.voice.*"):
        f.unlink()
    expected = total - sum(z - a for a, z in cuts)
    got = dur(tight / "raw.mkv")
    if abs(got - expected) > 1.0:
        print(f"failed: the tight take lasts {got:.1f} s, expected {expected:.1f} s (frame rate?)", file=sys.stderr)
        return 1
    sys.argv = ["dub.py", str(V)]
    dub.main()

    out.mkdir(parents=True, exist_ok=True)
    for lang in dub.LANGS:
        music(V / f"{clip}.voice.{lang}-burned.mp4", out / f"{clip}.{lang}.mp4")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as e:
        print(f"failed: {' '.join(map(str, e.cmd[:4]))}…\n{(e.stderr or '')[-1500:]}", file=sys.stderr)
        sys.exit(1)
