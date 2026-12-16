#!/bin/bash
#
# Local DNS: a dnsmasq VM that answers for <name>.<DNS_SUFFIX> and forwards
# everything else to public resolvers.

DNS_RECORDS_FILE="/etc/dnsmasq.d/local.conf"
HOST_RESOLVED_CONF="/etc/systemd/resolved.conf.d/multipass-dns.conf"

# Register <name>.<DNS_SUFFIX> on the DNS server.
# Usage: add_machine_to_dns <name> [ip]
# Without an IP the name must be a Multipass VM: its address is used and the
# VM itself is pointed at the DNS server.
add_machine_to_dns() {
    local machine_name="$1"
    local machine_ip="${2:-}"
    local dns_ip

    dns_ip=$(get_vm_ip "$DNS_VM_NAME")
    if [[ -z "$dns_ip" ]]; then
        msg_error "DNS server ${DNS_VM_NAME} is not running."
        return 1
    fi

    if [[ -z "$machine_ip" ]]; then
        if ! vm_exists "$machine_name"; then
            msg_error "No IP provided and ${machine_name} is not a Multipass VM."
            return 1
        fi
        machine_ip=$(get_vm_ip "$machine_name")
        if [[ -z "$machine_ip" ]]; then
            msg_error "Unable to obtain the IP of ${machine_name}"
            return 1
        fi

        msg_warn "Pointing ${machine_name} at the DNS server ${DNS_VM_NAME} (${dns_ip})"
        multipass exec "$machine_name" -- sudo bash -s -- "$dns_ip" "dns-${DNS_SUFFIX//./-}.conf" <<'REMOTE'
set -euo pipefail
mkdir -p /etc/systemd/resolved.conf.d
printf '[Resolve]\nDNS=%s\n' "$1" > "/etc/systemd/resolved.conf.d/$2"
systemctl restart systemd-resolved
REMOTE
    fi

    msg_warn "DNS: ${machine_name}.${DNS_SUFFIX} -> ${machine_ip}"
    multipass exec "$DNS_VM_NAME" -- sudo bash -s -- \
        "${machine_name}.${DNS_SUFFIX}" "$machine_ip" "$DNS_RECORDS_FILE" <<'REMOTE'
set -euo pipefail
touch "$3"
# Drop any previous record for the same name, then add the current one.
grep -v -F "address=/$1/" "$3" > "$3.new" || true
echo "address=/$1/$2" >> "$3.new"
mv "$3.new" "$3"
REMOTE
}

remove_machine_from_dns() {
    local machine_name="$1"

    if ! vm_is_running "$DNS_VM_NAME"; then
        msg_debug "${DNS_VM_NAME} is not running: nothing to remove for ${machine_name}."
        return 0
    fi

    msg_warn "DNS: removing ${machine_name}.${DNS_SUFFIX}"
    multipass exec "$DNS_VM_NAME" -- sudo bash -s -- \
        "${machine_name}.${DNS_SUFFIX}" "$DNS_RECORDS_FILE" <<'REMOTE'
set -euo pipefail
[[ -f "$2" ]] || exit 0
grep -v -F "address=/$1/" "$2" > "$2.new" || true
mv "$2.new" "$2"
REMOTE
}

restart_dns_service() {
    msg_debug "Restarting dnsmasq on ${DNS_VM_NAME}"
    multipass exec "$DNS_VM_NAME" -- sudo systemctl restart dnsmasq
}

# Print the systemd-resolved drop-in that routes only *.<DNS_SUFFIX> queries
# to the given server and leaves every other lookup untouched.
resolved_dropin() {
    printf '[Resolve]\nDNS=%s\nDomains=~%s\n' "$1" "$DNS_SUFFIX"
}

# Send only *.<DNS_SUFFIX> queries from the host to the cluster DNS server.
add_dns_to_host() {
    local dns_ip

    dns_ip=$(get_vm_ip "$DNS_VM_NAME")
    if [[ -z "$dns_ip" ]]; then
        msg_error "DNS server ${DNS_VM_NAME} is not running."
        return 1
    fi

    msg_info "Routing .${DNS_SUFFIX} lookups on this host to ${dns_ip} (sudo required)..."
    sudo mkdir -p "$(dirname "$HOST_RESOLVED_CONF")"
    resolved_dropin "$dns_ip" | sudo tee "$HOST_RESOLVED_CONF" > /dev/null
    sudo systemctl restart systemd-resolved

    msg_info "Done. Check with: resolvectl query ${VM_MAIN_NAME}.${DNS_SUFFIX}"
}

remove_dns_from_host() {
    if [[ ! -f "$HOST_RESOLVED_CONF" ]]; then
        msg_warn "${HOST_RESOLVED_CONF} not found: nothing to remove."
        return 0
    fi

    msg_info "Removing the .${DNS_SUFFIX} DNS configuration from this host (sudo required)..."
    sudo rm -f "$HOST_RESOLVED_CONF"
    sudo systemctl restart systemd-resolved
    msg_info "DNS configuration removed."
}

install_dnsmasq() {
    local dns_ip

    dns_ip=$(get_vm_ip "$DNS_VM_NAME")
    msg_info "Installing dnsmasq on ${DNS_VM_NAME}"

    multipass exec "$DNS_VM_NAME" -- sudo bash -s -- \
        "$DNS_SUFFIX" "${DNS_VM_NAME}.${DNS_SUFFIX}" "$dns_ip" "$DNS_RECORDS_FILE" <<'REMOTE'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
suffix="$1"

# Install while the stock resolver still works. The package may fail to start
# the service at this point, because systemd-resolved still holds port 53.
apt-get update -qq
apt-get install -y -qq dnsmasq > /dev/null 2>&1 || true
command -v dnsmasq > /dev/null

systemctl disable --now systemd-resolved > /dev/null 2>&1
rm -f /etc/resolv.conf
echo "nameserver 127.0.0.1" > /etc/resolv.conf

cat > /etc/dnsmasq.d/dns-public.conf <<CONF
# Managed by multipass-microk8s-cluster-demo.
# /etc/resolv.conf and /etc/hosts are ignored: answers come only from the
# address= records in $4 and from the upstream servers below.
no-resolv
no-hosts
server=1.1.1.1
server=8.8.8.8

# Never forward the local domain upstream.
domain=${suffix}
local=/${suffix}/
CONF

echo "address=/$2/$3" > "$4"

dnsmasq --test
systemctl enable dnsmasq > /dev/null 2>&1
systemctl restart dnsmasq
REMOTE
}

create_dns_server() {
    create_vm "$DNS_VM_NAME" "1Gb" "5Gb" "1" || return 1
    install_dnsmasq || return 1
    generate_dns_server_motd
    msg_info "DNS VM ${DNS_VM_NAME} is ready."
}
