#!/bin/bash
#
# Optional NGINX load balancer: one VM that proxies <service>.<DNS_SUFFIX>
# to the NodePort of the service on every cluster node.

# Host names answered by the load balancer (server_name in the template).
LB_HOSTNAMES=(demo-go demo-php static-site phpmyadmin mongodb pgadmin kibana redis rabbitmq jenkins)

launch_nginx_vm() {
    create_vm "$LOAD_BALANCE_HOSTNAME" "1Gb" "5Gb" "1" || return 1
    add_machine_to_dns "$LOAD_BALANCE_HOSTNAME"
}

# Print the NGINX configuration: the template, with every worker node added
# next to the main node in each upstream group.
generate_nginx_config() {
    local nodes

    nodes=$(list_worker_nodes | tr '\n' ' ')

    # shellcheck disable=SC2016  # literal variable names for envsubst
    envsubst '${VM_MAIN_NAME} ${DNS_SUFFIX}' < "${CONFIG_DIR}/nginx_lb.template" |
        awk -v main="${VM_MAIN_NAME}.${DNS_SUFFIX}" -v suffix="$DNS_SUFFIX" -v nodes="$nodes" '
            { print }
            $1 == "server" && index($2, main ":") == 1 {
                port = substr($2, length(main) + 2)
                count = split(nodes, node, " ")
                for (i = 1; i <= count; i++) printf "    server %s.%s:%s\n", node[i], suffix, port
            }'
}

install_nginx_in_vm() {
    multipass exec "$LOAD_BALANCE_HOSTNAME" -- sudo bash -s <<'REMOTE'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

command -v nginx > /dev/null && exit 0
apt-get update -qq
apt-get install -y -qq nginx > /dev/null
# Only the cluster names are served: drop the distribution welcome page.
rm -f /etc/nginx/sites-enabled/default
systemctl enable nginx > /dev/null 2>&1
REMOTE
}

# Load the current configuration. The file travels on standard input: the
# Multipass snap cannot read temporary files of the host.
configure_nginx_in_vm() {
    local site="/etc/nginx/sites-available/cluster-balancer"

    generate_nginx_config |
        multipass exec "$LOAD_BALANCE_HOSTNAME" -- sudo tee "$site" > /dev/null || return 1

    multipass exec "$LOAD_BALANCE_HOSTNAME" -- sudo bash -c "
        ln -sf '$site' /etc/nginx/sites-enabled/cluster-balancer &&
        nginx -t &&
        systemctl reload-or-restart nginx
    " < /dev/null
}

add_nginx_dns_entries() {
    local vm_ip name

    vm_ip=$(get_vm_ip "$LOAD_BALANCE_HOSTNAME")
    for name in "${LB_HOSTNAMES[@]}"; do
        add_machine_to_dns "$name" "$vm_ip" || return 1
    done
    restart_dns_service
}

create_nginx_lb() {
    launch_nginx_vm || return 1
    add_nginx_dns_entries || return 1
    install_nginx_in_vm || return 1
    configure_nginx_in_vm || return 1
    generate_nginx_motd
}

# Regenerate the configuration, for example after adding or removing a node.
refresh_nginx_lb() {
    if ! vm_is_running "$LOAD_BALANCE_HOSTNAME"; then
        msg_error "${LOAD_BALANCE_HOSTNAME} is not running."
        return 1
    fi
    configure_nginx_in_vm
}

destroy_nginx_lb() {
    local name

    if vm_is_running "$DNS_VM_NAME"; then
        for name in "$LOAD_BALANCE_HOSTNAME" "${LB_HOSTNAMES[@]}"; do
            remove_machine_from_dns "$name"
        done
        restart_dns_service
    fi
    remove_vm "$LOAD_BALANCE_HOSTNAME"
}
