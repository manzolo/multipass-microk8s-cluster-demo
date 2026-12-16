#!/bin/bash
#
# Check that the cluster is healthy: VMs running, nodes Ready, DNS records
# answering, enabled stacks available and their NodePorts reachable.

# shellcheck source=script/bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/script/bootstrap.sh"

case "${1:-}" in
    -h | --help)
        echo "Usage: $(basename "$0")"
        echo "Verify the running cluster. Exit status 0 only if every check passes."
        exit 0
        ;;
esac

check_command_exists multipass
show_cluster_info
verify_cluster
