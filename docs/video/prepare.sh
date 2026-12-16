#!/usr/bin/env bash
# Put the recording VM back to the starting state of the clip: no cluster, no
# .loc routing, a fresh checkout. Run it before EVERY take: a rehearsal
# creates the whole cluster too.
#
# Usage: TOUR_VM=user@ip docs/video/prepare.sh
set -euo pipefail
: "${TOUR_VM:?set TOUR_VM=user@ip}"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

rsync -a --delete --exclude .git --exclude .env.local --exclude 'docs/video/out' \
    "$repo/" "$TOUR_VM:lab/multipass-k8s-src/"

ssh "$TOUR_VM" 'bash -s' <<'REMOTE'
set -euo pipefail
pkill -x xfce4-terminal || true
# The cluster's bridges come and go: NetworkManager's tray would pop up "connection lost"
pkill -x nm-tray || true

# No cluster left from a previous take (the VM is disposable: every instance of demo goes)
ssh -n demo@localhost 'multipass delete --all --purge' || true
sudo rm -f /etc/systemd/resolved.conf.d/multipass-dns.conf
sudo systemctl restart systemd-resolved

checkout=/home/demo/lab/multipass-microk8s-cluster-demo
sudo rm -rf "$checkout"
sudo mkdir -p "$checkout"
sudo rsync -a ~/lab/multipass-k8s-src/ "$checkout/"
sudo tee "$checkout/.env.local" >/dev/null <<'ENV'
# Local overrides of .env (not committed)
UBUNTU_VERSION=24.04
MICROK8S_VERSION=1.35
INSTANCES=2
DEPLOY_DEMO_GO=true
ENV

# The demo shell: neutral prompt, starts in the checkout, and the prompt stamp that the recorder
# waits for. The stamp belongs to the recording user and /tmp is sticky: demo writes it through sudo.
sed -e 's|^export BROWSER=.*||' \
    -e "s|^PROMPT_COMMAND=.*|PROMPT_COMMAND='date +%s.%N \| sudo -n -u $USER tee /tmp/demo-prompt >/dev/null'|" \
    -e "s|^mkdir -p ~/lab/demo && cd ~/lab/demo|cd $checkout|" \
    ~/lab/video/demo.bashrc | sudo tee /home/demo/demo.bashrc >/dev/null
sudo chown -R demo:demo /home/demo/lab /home/demo/demo.bashrc

ssh -n demo@localhost 'multipass list'
REMOTE
