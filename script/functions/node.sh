#!/bin/bash
#
# Worker nodes: add, join, remove, health.

# Wait until MicroK8s reports ready on a VM.
# Usage: wait_for_microk8s_ready <vm> [timeout_seconds]
wait_for_microk8s_ready() {
    local vm_name="$1"
    local timeout="${2:-$READY_TIMEOUT}"
    local deadline=$((SECONDS + timeout))

    msg_warn "Waiting for MicroK8s to be ready on ${vm_name}..."
    until multipass exec "$vm_name" -- microk8s status --wait-ready --timeout 30 > /dev/null 2>&1; do
        if ((SECONDS >= deadline)); then
            msg_error "MicroK8s on ${vm_name} was not ready after ${timeout}s."
            return 1
        fi
        sleep 5
    done
    msg_info "MicroK8s is ready on ${vm_name}."
}

# Print the first free worker number (gaps left by removed nodes are reused).
get_available_node_number() {
    local number=1

    while vm_exists "${VM_NODE_PREFIX}${number}"; do
        number=$((number + 1))
    done
    echo "$number"
}

# Restart MicroK8s on the nodes Kubernetes reports as NotReady.
restart_microk8s_nodes() {
    local node_name not_ready_nodes

    msg_info "Checking nodes status..."
    not_ready_nodes=$(kubectl_main get nodes --no-headers | awk '$2 != "Ready" { print $1 }')

    if [[ -z "$not_ready_nodes" ]]; then
        msg_info "All nodes are ready."
        return 0
    fi

    for node_name in $not_ready_nodes; do
        restart_node "$node_name" || true
    done
}

restart_node() {
    local node_name="$1"

    if ! multipass exec "$node_name" -- true > /dev/null 2>&1; then
        msg_error "Node ${node_name} is not reachable. Skipping restart."
        return 1
    fi

    msg_warn "Restarting MicroK8s on ${node_name}..."
    if ! retry_command 3 2 multipass exec "$node_name" -- sudo snap restart microk8s > /dev/null 2>&1; then
        msg_error "Failed to restart MicroK8s on ${node_name}."
        return 1
    fi

    wait_for_microk8s_ready "$node_name"
}

# Join a prepared VM to the cluster as a worker.
node_cluster_join() {
    local node_name="$1"
    local join_command

    # "microk8s join <ip>:25000/<token>/<hash>", one line per address of the main node.
    join_command=$(multipass exec "$VM_MAIN_NAME" -- microk8s add-node --format short | head -n 1)
    if [[ "$join_command" != "microk8s join "* ]]; then
        msg_error "Could not obtain a join token from ${VM_MAIN_NAME}."
        return 1
    fi

    msg_warn "Joining ${node_name} to the cluster..."
    # shellcheck disable=SC2086  # the join command is a word list by design
    if ! multipass exec "$node_name" -- $join_command --worker; then
        msg_error "Failed to join ${node_name} to the cluster."
        return 1
    fi
    msg_info "${node_name} joined the cluster."
}

CALICO_NODENAME_FILE="/var/snap/microk8s/current/var/lib/calico/nodename"

# Workers are clones of the main node, so they start with the Calico identity
# of the main node. Until calico-node rewrites it, pods created on the worker
# take an address from the block of the main node and cannot be reached from
# the other nodes. Drop the stale identity before joining...
forget_calico_identity() {
    multipass exec "$1" -- sudo rm -f "$CALICO_NODENAME_FILE"
}

# ...and wait for the right one before anything is scheduled on the worker.
wait_for_pod_network() {
    local node_name="$1"
    local deadline=$((SECONDS + READY_TIMEOUT))
    local current=""

    msg_warn "Waiting for the pod network on ${node_name}..."
    while true; do
        current=$(multipass exec "$node_name" -- sudo cat "$CALICO_NODENAME_FILE" 2> /dev/null || true)
        [[ "$current" == "$node_name" ]] && break
        if ((SECONDS >= deadline)); then
            msg_error "The pod network on ${node_name} was not ready after ${READY_TIMEOUT}s."
            return 1
        fi
        sleep 3
    done

    if ! kubectl_main rollout status daemonset/calico-node -n kube-system --timeout="${READY_TIMEOUT}s" > /dev/null; then
        msg_error "calico-node did not finish rolling out."
        return 1
    fi
    msg_info "Pod network ready on ${node_name}."
}

# Wait until Kubernetes reports a node as Ready.
wait_for_node_ready() {
    local node_name="$1"

    if ! retry_command 30 5 kubectl_main wait --for=condition=Ready "node/${node_name}" --timeout=10s > /dev/null 2>&1; then
        msg_error "Node ${node_name} did not become Ready."
        return 1
    fi
    msg_info "Node ${node_name} is Ready."
}

# Usage: add_node [count]   (default: 1)
add_node() {
    local count="${1:-1}"
    local i node_name
    local new_nodes=()

    if ! [[ "$count" =~ ^[0-9]+$ ]]; then
        msg_error "Invalid number of nodes: ${count}"
        return 1
    fi
    if ! vm_exists "$NODE_TEMPLATE"; then
        msg_error "Worker template ${NODE_TEMPLATE} not found. Create the cluster first."
        return 1
    fi

    for ((i = 1; i <= count; i++)); do
        node_name="${VM_NODE_PREFIX}$(get_available_node_number)"
        msg_warn "Cloning VM: ${node_name}"
        clone_vm "$node_name" "$NODE_TEMPLATE" || return 1
        multipass start "$node_name" || return 1
        new_nodes+=("$node_name")
    done

    for node_name in "${new_nodes[@]}"; do
        wait_for_microk8s_ready "$node_name" || return 1
        add_machine_to_dns "$node_name" || return 1
        restart_dns_service || return 1
        forget_calico_identity "$node_name" || return 1
        node_cluster_join "$node_name" || return 1
        wait_for_node_ready "$node_name" || return 1
        wait_for_pod_network "$node_name" || return 1
    done
}

# Print the volume claims whose data lives on a node (hostpath volumes are
# tied to the node where they were created). Fails if the cluster cannot be
# asked: an unknown answer must never be read as "no volumes".
list_node_volumes() {
    local volumes

    volumes=$(kubectl_main get persistentvolumes --no-headers \
        -o 'custom-columns=NODE:.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0],NAMESPACE:.spec.claimRef.namespace,CLAIM:.spec.claimRef.name' \
        2> /dev/null) || return 1
    awk -v node="$1" '$1 == node { print $2 "/" $3 }' <<< "$volumes"
}

# Usage: remove_node <worker> [--force]
# Without --force a worker that holds volumes is not removed: deleting it
# destroys their data and leaves the pods that use them Pending.
remove_node() {
    local vm_name="$1"
    local force="${2:-}"
    local volumes

    if ! list_worker_nodes | grep -qxF "$vm_name"; then
        msg_error "${vm_name} is not a worker node of this cluster."
        return 1
    fi
    if (($(count_worker_nodes) <= 1)); then
        msg_error "Cannot remove the last worker node."
        return 1
    fi

    if ! volumes=$(list_node_volumes "$vm_name"); then
        msg_error "Could not list the volumes on ${vm_name}: not removing it."
        return 1
    fi
    if [[ -n "$volumes" && "$force" != "--force" ]]; then
        msg_error "${vm_name} holds the data of: ${volumes//$'\n'/, }"
        msg_error "Removing it destroys those volumes. Repeat with --force to proceed."
        return 1
    fi

    msg_warn "Draining node: ${vm_name}"
    kubectl_main cordon "$vm_name" || return 1
    kubectl_main drain "$vm_name" --ignore-daemonsets --delete-emptydir-data --force --timeout=120s || return 1

    multipass exec "$vm_name" -- sudo microk8s leave > /dev/null 2>&1 || true
    multipass exec "$VM_MAIN_NAME" -- sudo microk8s remove-node "$vm_name" --force || true

    remove_machine_from_dns "$vm_name"
    restart_dns_service
    remove_vm "$vm_name"
}
