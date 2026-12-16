#!/bin/bash
#
# Virtual machine lifecycle: create, clone, remove, MicroK8s install, client VM.

# Usage: create_vm <name> <ram> <disk> <cpus> [image]
create_vm() {
    local vm_name="$1"
    local ram="$2"
    local hdd="$3"
    local cpu="$4"
    local image="${5:-$UBUNTU_VERSION}"

    if vm_exists "$vm_name"; then
        msg_error "VM ${vm_name} already exists. Remove it first (./destroy_kube_vms.sh)."
        return 1
    fi

    msg_warn "Creating VM: ${vm_name} (Ubuntu ${image}, ${cpu} CPU, ${ram} RAM, ${hdd} disk)"
    if ! multipass launch "$image" --memory "$ram" --disk "$hdd" --cpus "$cpu" --name "$vm_name"; then
        msg_error "Failed to create VM: ${vm_name}"
        return 1
    fi
}

# Delete one instance, by exact name. Other deleted instances are left alone.
remove_vm() {
    local vm_name="$1"

    if ! vm_exists "$vm_name"; then
        msg_debug "VM ${vm_name} does not exist. Skipping removal."
        return 0
    fi

    msg_warn "Removing VM: ${vm_name}"
    if ! multipass delete --purge "$vm_name" > /dev/null 2>&1; then
        msg_error "Failed to remove VM: ${vm_name}"
        return 1
    fi
}

clone_vm() {
    local new_vm_name="$1"
    local source_vm="$2"

    if ! multipass clone "$source_vm" --name "$new_vm_name"; then
        msg_error "Failed to clone ${source_vm} into ${new_vm_name}"
        return 1
    fi
}

stop_vm() {
    local vm_name="$1"

    if [[ "$FORCE_STOP_VM" == "true" ]]; then
        multipass stop --force "$vm_name"
    else
        multipass stop "$vm_name"
    fi
}

install_docker() {
    local vm_name="$1"

    msg_info "Installing Docker on ${vm_name}..."
    if ! multipass exec "$vm_name" -- bash -s <<'REMOTE'; then
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do
    sudo apt-get remove -y "$pkg" > /dev/null 2>&1 || true
done

sudo apt-get update -qq
sudo apt-get install -y -qq ca-certificates curl > /dev/null
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" |
    sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update -qq

sudo apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin > /dev/null
sudo usermod -aG docker ubuntu
sudo systemctl enable --now docker
REMOTE
        msg_error "Failed to install Docker on ${vm_name}."
        return 1
    fi
}

# Install MicroK8s on a VM using the remote helper script.
k8s_vm_setup() {
    local vm_name="$1"

    multipass transfer script/remote/install_microk8s.sh "${vm_name}:/home/ubuntu/install_microk8s.sh" || return 1
    multipass exec "$vm_name" -- bash /home/ubuntu/install_microk8s.sh "$MICROK8S_VERSION" < /dev/null || return 1
    multipass exec "$vm_name" -- rm -f /home/ubuntu/install_microk8s.sh < /dev/null
}

main_vm_setup() {
    create_vm "$VM_MAIN_NAME" "$MAIN_RAM" "$MAIN_HDD_GB" "$MAIN_CPU" || return 1
    add_machine_to_dns "$VM_MAIN_NAME" || return 1
    restart_dns_service || return 1

    msg_info "=== Installing MicroK8s ${MICROK8S_VERSION} on ${VM_MAIN_NAME} ==="
    k8s_vm_setup "$VM_MAIN_NAME"
}

# Clone the freshly installed main node into the template used for the workers.
k8s_vm_save_template() {
    msg_info "=== Saving ${VM_MAIN_NAME} as worker template (${NODE_TEMPLATE}) ==="
    multipass stop "$VM_MAIN_NAME" || return 1
    clone_vm "$NODE_TEMPLATE" "$VM_MAIN_NAME" || return 1
    multipass start "$VM_MAIN_NAME" || return 1
    wait_for_microk8s_ready "$VM_MAIN_NAME"
}

###############################################################################
# Client VM: a small desktop reachable over RDP, to browse the cluster.
###############################################################################

client_vm_setup() {
    local host_locale host_keyboard_layout

    host_locale="${LANG:-en_US.UTF-8}"
    host_keyboard_layout=$(localectl status 2> /dev/null | awk '/X11 Layout/ { print $3 }')
    host_keyboard_layout="${host_keyboard_layout:-us}"

    if ! [[ "$host_locale" =~ ^[A-Za-z_.@0-9-]+$ && "$host_keyboard_layout" =~ ^[a-z,]+$ ]]; then
        msg_error "Unexpected host locale or keyboard layout: ${host_locale} / ${host_keyboard_layout}"
        return 1
    fi

    create_vm "$CLIENT_HOSTNAME" "1Gb" "10Gb" "1" || return 1
    add_machine_to_dns "$CLIENT_HOSTNAME" || return 1
    restart_dns_service || return 1

    msg_warn "Installing the desktop on ${CLIENT_HOSTNAME} (this takes a few minutes)..."
    if ! multipass exec "$CLIENT_HOSTNAME" -- env \
        HOST_LOCALE="$host_locale" HOST_KEYBOARD="$host_keyboard_layout" bash -s <<'REMOTE'; then
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

sudo apt-get update -qq
sudo -E apt-get install -y -qq xfce4 firefox xrdp > /dev/null
echo 'xfce4-session' > ~/.xsession
chmod +x ~/.xsession
# Demo credentials, reachable only from the host through the Multipass network.
echo 'ubuntu:ubuntu' | sudo chpasswd

sudo locale-gen "$HOST_LOCALE" > /dev/null
sudo update-locale LANG="$HOST_LOCALE"

sudo sed -i "s/^XKBLAYOUT=.*/XKBLAYOUT=\"${HOST_KEYBOARD}\"/" /etc/default/keyboard
sudo -E dpkg-reconfigure -f noninteractive keyboard-configuration
echo "setxkbmap ${HOST_KEYBOARD}" >> ~/.bashrc

sudo systemctl enable xrdp > /dev/null 2>&1
REMOTE
        msg_error "Failed to configure the client VM: ${CLIENT_HOSTNAME}"
        return 1
    fi

    multipass restart "$CLIENT_HOSTNAME" || return 1
    msg_info "Client VM ready. Connect with RDP (user: ubuntu, password: ubuntu)."
}

client_vm_rdp() {
    local remmina_file vm_ip

    check_command_exists remmina
    multipass start "$CLIENT_HOSTNAME"

    vm_ip=$(get_vm_ip "$CLIENT_HOSTNAME")
    if [[ -z "$vm_ip" ]]; then
        msg_error "Failed to get the IP address of ${CLIENT_HOSTNAME}"
        return 1
    fi

    # Private temporary profile, removed as soon as Remmina exits.
    remmina_file=$(mktemp --tmpdir="${XDG_RUNTIME_DIR:-/tmp}" "${CLIENT_HOSTNAME}.XXXXXX.remmina")
    cat > "$remmina_file" <<PROFILE
[remmina]
protocol=RDP
name=${CLIENT_HOSTNAME}
server=${vm_ip}
username=ubuntu
password=ubuntu
resolution=1280x800
ignore-certificate=1
color-depth=32
sound=1
PROFILE

    (
        remmina -c "$remmina_file" > /dev/null 2>&1 || true
        rm -f "$remmina_file"
    ) &
    disown

    msg_info "RDP connection to ${CLIENT_HOSTNAME} (${vm_ip}) started."
}

client_vm_remove() {
    remove_machine_from_dns "$CLIENT_HOSTNAME"
    if vm_is_running "$DNS_VM_NAME"; then
        restart_dns_service
    fi
    remove_vm "$CLIENT_HOSTNAME"
    msg_info "Client VM removed."
}

client_vm_stop() {
    multipass stop --force "$CLIENT_HOSTNAME"
}

client_vm_start() {
    multipass start "$CLIENT_HOSTNAME"
}
