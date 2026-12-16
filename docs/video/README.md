# The demo video

The video linked from the main README is recorded from the scripts in this folder, in a
disposable Lubuntu virtual machine with nested virtualisation: the cluster on screen is created,
checked and destroyed for real. Nothing here is needed to use the project.

| File | What it is |
|---|---|
| `clips/01-cluster-tour.mjs` | The clip: its lines (English and Italian) and the moves on screen |
| `clips/lib.mjs` | Shared moves: the terminal, waiting for a prompt or a menu, keys |
| `studio-install.sh` | Sets up the VM once: Multipass, the terminal, the `demo` user, the image cache |
| `prepare.sh` | Puts the VM back to the starting state (no cluster, fresh checkout); run it before **every** take |
| `finish.py TAKE` | Voices, cut of the frozen stretches, subtitles, dubbing and music: `out/<clip>.{en,it}.mp4` |
| `spoken.json` | How the voice must pronounce the project's names |
| `posters/` | The preview image shown in the main README |
| `MUSIC-CREDITS.md` | The background music and its licence |

The recorder (`rec.mjs`) and the voice (XTTS-v2) come from the author's lab and are not in this
repository; the commands below show the order, not a turnkey setup.

```bash
TOUR_VM=user@vm docs/video/studio-install.sh                          # once
TOUR_VM=user@vm docs/video/prepare.sh                                 # before every take
node tools/tour/rec.mjs docs/video/clips/01-cluster-tour.mjs --dry    # rehearsal: one screenshot per line
node tools/tour/rec.mjs docs/video/clips/01-cluster-tour.mjs          # the take (about 10 minutes)
python3 docs/video/finish.py artifacts/tour/out/01-cluster-tour       # the two videos
```

Notes for the stage:

- The `demo` user logs in through `ssh demo@localhost`: Multipass is a snap, and snap refuses
  commands started with `sudo -u demo` from another user's session.
- Multipass trusts its first client only: `studio-install.sh` lets `demo` authenticate once with a
  throwaway passphrase.
- The cluster's creation takes six to ten minutes inside the nested VM: the clip fast-forwards it.
- The browser keeps its connection open, so reloading the page always reaches the same pod: the
  load spreading is shown with `curl`, one connection per request.

Everything needed to record the clip again is text, in this folder: a clip is re-recorded, not
restored. The finished videos are the assets of the `videos-1` release.
