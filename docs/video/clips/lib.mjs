// Shared moves of the clips (adapted from BashCollection's docs/video/clips/lib.mjs).
// The terminal is xfce4-terminal: the recorder's qterminal draws whiptail's boxes poorly.
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// A full-screen terminal with the shell of the VM's `demo` user. demo logs in through ssh on
// localhost: Multipass is a snap, and snap refuses commands started with `sudo -u demo` from
// another user's session.
export async function openTerm(d, { font = 15 } = {}) {
  const shell = "ssh -t demo@localhost env LC_ALL=C.UTF-8 bash --rcfile /home/demo/demo.bashrc -i";
  d.vm("pkill -x qterminal; pkill -x xfce4-terminal; sleep 1; " +
       "for k in menukey mnemonics; do DISPLAY=:0 xfconf-query -c xfce4-terminal -p /shortcuts-no-$k -n -t bool -s true; done; " +
       `DISPLAY=:0 setsid -f xfce4-terminal --disable-server --hide-menubar --hide-scrollbar --hide-borders --hide-toolbar ` +
       `--title=demo --font='DejaVu Sans Mono ${font}' --color-bg='#2b2f33' --color-text='#e6e6e6' -x ${shell} </dev/null >/dev/null 2>&1`);
  for (let i = 0; i < 40; i++) {
    await sleep(250);
    try { d.vm("DISPLAY=:0 xdotool search --class xfce4-terminal >/dev/null"); break; } catch {}
  }
  await sleep(1500);
  await focusTerm(d);
  d.vm("DISPLAY=:0 sh -c 'w=$(xdotool search --class xfce4-terminal | tail -1); " +
       "wmctrl -i -r $w -b add,maximized_vert,maximized_horz 2>/dev/null || xdotool windowsize $w 1600 860 windowmove $w 0 0'");
  await sleep(1200);
  await d.run("clear", { record: false });
}

export async function focusTerm(d) {
  d.vm("DISPLAY=:0 sh -c 'xdotool windowactivate --sync $(xdotool search --class xfce4-terminal | tail -1)'");
  await sleep(500);
}

export async function focusBrowser(d) {
  d.vm("DISPLAY=:0 sh -c 'xdotool windowactivate --sync $(xdotool search --class chromium | tail -1)'");
  await sleep(500);
}

// Waits until a whiptail box whose command line contains `text` is on screen.
export async function dialog(d, text, timeout = 90000) {
  const until = Date.now() + timeout;
  while (Date.now() < until) {
    if (d.vm(`pgrep -af '^whiptail' | grep -c -- '${text}' || true`).trim() !== "0") { await sleep(600); return; }
    await sleep(300);
  }
  throw new Error(`no dialog with: ${text}`);
}

export async function keys(d, ...ks) { for (const k of ks) { await d.key(k); await sleep(450); } }

// A command run as demo, off camera.
export const asDemo = (d, cmd) => d.vm(`ssh -n demo@localhost '${cmd.replace(/'/g, `'\\''`)}'`);

// The prompt stamp now; waitPrompt(d, stamp) waits until the shell shows its next prompt,
// without typing anything (for a command started with run(cmd, { wait: false })).
export const stamp = (d) => d.vm("cat /tmp/demo-prompt 2>/dev/null || true");
export async function waitPrompt(d, before, timeout = 1200000) {
  const until = Date.now() + timeout;
  while (Date.now() < until) {
    if (stamp(d) !== before) return;
    await sleep(1000);
  }
  throw new Error("no prompt");
}
