#!/usr/bin/env bash
# Set up the recording VM once (rerunnable): Multipass, the terminal, the
# `demo` user and a copy of this checkout.
#
# Usage: TOUR_VM=user@ip docs/video/studio-install.sh
#   (in the author's setup: eval "$(mbot studio env)" after `mbot studio up`
#    and `mbot studio sudo on`)
#
# The recording VM needs nested virtualisation (/dev/kvm): the cluster's
# Multipass VMs run inside it. Nothing here is needed to use the project: it
# only sets the stage for docs/video/clips/.
set -euo pipefail
: "${TOUR_VM:?set TOUR_VM=user@ip}"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

ssh "$TOUR_VM" 'bash -s' <<'REMOTE'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
[ -e /dev/kvm ] || { echo "no /dev/kvm: nested virtualisation is off" >&2; exit 1; }
sudo apt-get -o DPkg::Lock::Timeout=900 update -qq
sudo apt-get -o DPkg::Lock::Timeout=900 install -y -qq xfce4-terminal wmctrl xdotool gettext-base curl dnsutils >/dev/null
snap list multipass >/dev/null 2>&1 || sudo snap install multipass >/dev/null
for _ in $(seq 60); do multipass version >/dev/null 2>&1 && break; sleep 2; done

# The on-screen user: its name is the only one the clip may show. Passwordless sudo inside this
# disposable recording VM only; the sudo group also opens the Multipass socket.
id demo >/dev/null 2>&1 || sudo useradd -m -s /bin/bash demo
sudo usermod -aG sudo demo
echo "demo ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/demo-video >/dev/null
sudo chmod 440 /etc/sudoers.d/demo-video
sudo -u demo mkdir -p /home/demo/lab
# demo logs in through ssh on localhost: snap refuses commands started with `sudo -u demo`
# from another user's session ("not a snap cgroup"), a real login gets its own session
[ -f ~/.ssh/id_ed25519 ] || ssh-keygen -q -t ed25519 -N '' -f ~/.ssh/id_ed25519
sudo install -d -o demo -g demo -m 700 /home/demo/.ssh
sudo install -o demo -g demo -m 600 ~/.ssh/id_ed25519.pub /home/demo/.ssh/authorized_keys
ssh-keygen -F localhost >/dev/null || ssh-keyscan -t ed25519 localhost 2>/dev/null >> ~/.ssh/known_hosts
ssh -n -o BatchMode=yes demo@localhost true
# Multipass trusts its first client only: demo authenticates once with a throwaway passphrase
if ! ssh -n demo@localhost multipass list >/dev/null 2>&1; then
    pass=$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9')
    multipass set local.passphrase="$pass" </dev/null   # the recording user is the trusted client
    for _ in $(seq 30); do   # the daemon restarts after a settings change
        ssh -n demo@localhost "multipass authenticate '$pass'" 2>/dev/null && break
        sleep 2
    done
    ssh -n demo@localhost multipass list >/dev/null
fi
REMOTE

rsync -a --delete --exclude .git --exclude .env.local --exclude 'docs/video/out' \
    "$repo/" "$TOUR_VM:lab/multipass-k8s-src/"

ssh "$TOUR_VM" 'bash -s' <<'REMOTE'
set -euo pipefail
# Warm the image cache: the first launch of a release downloads it (about 600 MB)
ssh -n demo@localhost 'multipass info warm-up >/dev/null 2>&1 || multipass launch 24.04 --name warm-up --cpus 1 --memory 1G --disk 5G >/dev/null
multipass delete --purge warm-up; multipass version'
REMOTE
