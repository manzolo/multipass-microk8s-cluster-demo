#!/bin/bash
#
# Runs inside a VM: installs MicroK8s and the shell tooling of the demo.
# Usage: install_microk8s.sh [channel]     (default channel: 1.35)

set -euo pipefail

MICROK8S_VERSION="${1:-1.35}"
export DEBIAN_FRONTEND=noninteractive

enable_hostpath_storage() {
    local attempt

    for attempt in 1 2 3; do
        if sudo microk8s enable hostpath-storage; then
            echo "hostpath-storage enabled."
            return 0
        fi
        echo "Enabling hostpath-storage failed (attempt ${attempt}/3). Retrying..."
        sleep 5
    done

    echo "Failed to enable hostpath-storage." >&2
    return 1
}

# zsh with oh-my-zsh, autosuggestions and the kubectl plugin: a nicer shell
# for the demo. Not needed by the cluster, so a failure here is not fatal.
install_zsh() {
    local plugins_dir="$HOME/.oh-my-zsh/custom/plugins"

    echo "Installing zsh and plugins..."
    sudo apt-get update -qq
    sudo apt-get install -y -qq zsh git curl fonts-powerline > /dev/null

    sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended > /dev/null 2>&1
    git clone --quiet --depth 1 https://github.com/zsh-users/zsh-autosuggestions.git "${plugins_dir}/zsh-autosuggestions"
    git clone --quiet --depth 1 https://github.com/zsh-users/zsh-syntax-highlighting.git "${plugins_dir}/zsh-syntax-highlighting"
    chmod -R g-w,o-w "$plugins_dir"

    sed -i 's/^plugins=(.*)/plugins=(git kubectl zsh-autosuggestions zsh-syntax-highlighting)/' "$HOME/.zshrc"
    sed -i 's/^ZSH_THEME=".*"/ZSH_THEME="agnoster"/' "$HOME/.zshrc"
    sudo chsh -s "$(command -v zsh)" ubuntu

    echo "zsh installed."
}

sudo swapoff -a

echo "Installing MicroK8s ${MICROK8S_VERSION}/stable..."
sudo snap install microk8s --classic --channel="${MICROK8S_VERSION}/stable"
sudo usermod -a -G microk8s ubuntu

sudo snap alias microk8s.kubectl kubectl
sudo snap alias microk8s.kubectl k
sudo snap alias microk8s.helm helm
sudo snap alias microk8s.helm3 helm3

echo "Waiting for MicroK8s to be ready..."
sudo microk8s status --wait-ready --timeout 600 > /dev/null

enable_hostpath_storage
sudo microk8s status --wait-ready --timeout 600 > /dev/null

install_zsh || echo "Warning: zsh setup failed, continuing with bash." >&2
