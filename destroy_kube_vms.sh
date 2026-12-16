#!/bin/bash
#
# Destroy the cluster VMs: workers, main node, worker template, client, DNS server.
# Only the instances of this project are removed, matched by exact name.

# shellcheck source=script/bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/script/bootstrap.sh"

usage() {
    cat <<EOF
Usage: $(basename "$0") [-y] [-a] [-h]

Delete the cluster VMs for good.

  -y, --yes   do not ask for confirmation (required when not on a terminal)
  -a, --all   also delete the load balancer (${LOAD_BALANCE_HOSTNAME}) and Rancher (${RANCHER_HOSTNAME})
  -h, --help  show this help
EOF
}

assume_yes=false
remove_all=false

while (($# > 0)); do
    case "$1" in
        -y | --yes) assume_yes=true ;;
        -a | --all) remove_all=true ;;
        -h | --help)
            usage
            exit 0
            ;;
        *)
            usage >&2
            exit 2
            ;;
    esac
    shift
done

check_command_exists multipass

if [[ "$remove_all" == "true" ]]; then
    mapfile -t targets < <(list_project_vms)
else
    mapfile -t targets < <(
        list_cluster_vms
        if vm_exists "$CLIENT_HOSTNAME"; then echo "$CLIENT_HOSTNAME"; fi
    )
fi
if vm_exists "$NODE_TEMPLATE"; then
    targets+=("$NODE_TEMPLATE")
fi

if ((${#targets[@]} == 0)); then
    msg_info "Nothing to remove: no VM of this project exists."
    exit 0
fi

msg_warn "These VMs will be deleted for good:"
printf '  %s\n' "${targets[@]}"

if [[ "$assume_yes" != "true" ]]; then
    [[ -t 0 ]] || msg_fatal "Not on a terminal: pass --yes to confirm."
    read -r -p "Proceed? [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || msg_fatal "Aborted."
fi

if [[ "$remove_all" == "true" ]]; then
    destroy_nginx_lb
    destroy_rancher
fi
destroy_cluster

msg_warn "Remaining Multipass instances:"
multipass list
