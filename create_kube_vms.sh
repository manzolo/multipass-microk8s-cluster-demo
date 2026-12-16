#!/bin/bash
#
# Create the whole cluster: DNS server, main node, worker nodes, enabled stacks.

# shellcheck source=script/bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/script/bootstrap.sh"

usage() {
    cat <<EOF
Usage: $(basename "$0") [-h]

Create a MicroK8s cluster on Multipass VMs:
  1. a DNS server (${DNS_VM_NAME}) for the .${DNS_SUFFIX} domain
  2. the main node (${VM_MAIN_NAME})
  3. ${INSTANCES} worker node(s) (${VM_NODE_PREFIX}1, ${VM_NODE_PREFIX}2, ...)
  4. the stacks enabled with DEPLOY_<NAME>=true

Configuration is read from .env, then .env.local, then the environment:
  UBUNTU_VERSION=${UBUNTU_VERSION} MICROK8S_VERSION=${MICROK8S_VERSION} INSTANCES=${INSTANCES} $(basename "$0")

The exit status is 0 only if the cluster passes the final verification.
EOF
}

case "${1:-}" in
    -h | --help)
        usage
        exit 0
        ;;
    "") ;;
    *)
        usage >&2
        exit 2
        ;;
esac

create_env_local
# Pick up the stacks enabled in a freshly created .env.local.
load_env_files

start_seconds=$SECONDS
msg_info "Cluster creation started at $(date '+%Y-%m-%d %H:%M:%S')"

status=0
create_cluster || status=$?

msg_info "Cluster creation finished in $(((SECONDS - start_seconds) / 60)) min $(((SECONDS - start_seconds) % 60)) s"
exit "$status"
