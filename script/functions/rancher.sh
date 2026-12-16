#!/bin/bash
#
# Optional Rancher server: a dedicated VM running Rancher in Docker.

start_rancher() {
    local vm_name="$1"

    msg_info "Starting Rancher ${RANCHER_VERSION} on ${vm_name}..."
    multipass exec "$vm_name" -- bash -c 'cat > docker-compose.yml' <<COMPOSE
services:
  rancher:
    image: rancher/rancher:${RANCHER_VERSION}
    container_name: rancher
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    privileged: true
    volumes:
      - rancher_data:/var/lib/rancher

volumes:
  rancher_data:
COMPOSE

    if ! multipass exec "$vm_name" -- sudo docker compose up -d --quiet-pull; then
        msg_error "Failed to start Rancher on ${vm_name}."
        return 1
    fi
}

# Wait for Rancher to print its bootstrap password and show the setup links.
wait_for_rancher_password() {
    local timeout=600
    local deadline=$((SECONDS + timeout))
    local password="" vm_ip

    msg_warn "Waiting for Rancher to start (up to ${timeout}s)..."
    while [[ -z "$password" ]]; do
        if ((SECONDS >= deadline)); then
            msg_error "Rancher did not print its bootstrap password within ${timeout}s."
            return 1
        fi
        sleep 5
        password=$(multipass exec "$RANCHER_HOSTNAME" -- sudo docker logs rancher 2>&1 |
            awk '/Bootstrap Password:/ { print $NF; exit }' || true)
    done

    vm_ip=$(get_vm_ip "$RANCHER_HOSTNAME")
    msg_info "Complete the Rancher setup at one of these links:"
    msg_warn "https://${vm_ip}/dashboard/?setup=${password}"
    msg_warn "https://${RANCHER_HOSTNAME}.${DNS_SUFFIX}/dashboard/?setup=${password}"
}

create_rancher() {
    create_vm "$RANCHER_HOSTNAME" "4Gb" "20Gb" "2" "$RANCHER_UBUNTU_VERSION" || return 1
    add_machine_to_dns "$RANCHER_HOSTNAME" || return 1
    restart_dns_service || return 1
    install_docker "$RANCHER_HOSTNAME" || return 1
    start_rancher "$RANCHER_HOSTNAME" || return 1
    add_motd_rancher "$RANCHER_HOSTNAME"
    wait_for_rancher_password
}

destroy_rancher() {
    if vm_is_running "$DNS_VM_NAME"; then
        remove_machine_from_dns "$RANCHER_HOSTNAME"
        restart_dns_service
    fi
    remove_vm "$RANCHER_HOSTNAME"
}
