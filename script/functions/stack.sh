#!/bin/bash
#
# Application stacks. A stack is one manifest, config/<name>.yaml, deployed in
# the namespace <name> and switched on by DEPLOY_<NAME>=true.

REMOTE_CONFIG_DIR="/home/ubuntu/microk8s_demo_config"

# Print the names of all available stacks.
list_stacks() {
    local file
    for file in "${CONFIG_DIR}"/*.yaml; do
        basename "$file" .yaml
    done
}

# Print the name of the variable that enables a stack (demo-go -> DEPLOY_DEMO_GO).
stack_deploy_var() {
    local name="${1^^}"
    echo "DEPLOY_${name//-/_}"
}

stack_is_enabled() {
    local var
    var=$(stack_deploy_var "$1")
    [[ "${!var:-false}" == "true" ]]
}

list_enabled_stacks() {
    local stack
    for stack in $(list_stacks); do
        if stack_is_enabled "$stack"; then
            echo "$stack"
        fi
    done
}

# Copy the manifests to the main node, replacing any previous copy.
sync_stack_manifests() {
    multipass exec "$VM_MAIN_NAME" -- rm -rf "$REMOTE_CONFIG_DIR"
    multipass exec "$VM_MAIN_NAME" -- mkdir -p "$REMOTE_CONFIG_DIR"
    multipass transfer "${CONFIG_DIR}"/*.yaml "${VM_MAIN_NAME}:${REMOTE_CONFIG_DIR}/"
}

# Render a manifest (only ${DNS_SUFFIX} is substituted) and pass it to kubectl.
# Usage: kubectl_stack <apply|delete> <stack> [kubectl args...]
kubectl_stack() {
    local action="$1"
    local stack="$2"
    shift 2

    # shellcheck disable=SC2016  # expanded on the node, not here
    multipass exec "$VM_MAIN_NAME" -- env DNS_SUFFIX="$DNS_SUFFIX" bash -c \
        'envsubst "\${DNS_SUFFIX}" < "$1" | kubectl "$2" "${@:3}" -f -' \
        _ "${REMOTE_CONFIG_DIR}/${stack}.yaml" "$action" "$@"
}

apply_stack() {
    kubectl_stack apply "$1"
}

delete_stack() {
    kubectl_stack delete "$1" --ignore-not-found
}

# Wait until every Deployment and StatefulSet of a stack is rolled out.
# Usage: wait_stack_ready <stack> [timeout_seconds]
wait_stack_ready() {
    local stack="$1"
    local timeout="${2:-$ROLLOUT_TIMEOUT}"

    # shellcheck disable=SC2016  # expanded on the node, not here
    multipass exec "$VM_MAIN_NAME" -- bash -c '
        namespace="$1"
        timeout="$2"
        workloads=$(kubectl get deployments,statefulsets -n "$namespace" -o name) || exit 1
        [ -n "$workloads" ] || { echo "No workloads found in namespace $namespace" >&2; exit 1; }
        for workload in $workloads; do
            kubectl rollout status "$workload" -n "$namespace" --timeout="${timeout}s" || exit 1
        done
    ' _ "$stack" "$timeout"
}

deploy_stack() {
    local stack="$1"

    msg_warn "Deploying stack: ${stack}"
    if ! retry_command 3 5 apply_stack "$stack"; then
        msg_error "Failed to apply stack: ${stack}"
        return 1
    fi
    if ! wait_stack_ready "$stack"; then
        msg_error "Stack ${stack} did not become ready within ${ROLLOUT_TIMEOUT}s."
        return 1
    fi
    msg_info "Stack ${stack} is ready."
}

# Deploy every stack enabled in the configuration. Returns 1 if any failed.
deploy_enabled_stacks() {
    local stack
    local failed=()

    msg_info "=== Deploying application stacks ==="
    sync_stack_manifests

    for stack in $(list_enabled_stacks); do
        deploy_stack "$stack" || failed+=("$stack")
    done

    if ((${#failed[@]} > 0)); then
        msg_error "Stacks not ready: ${failed[*]}"
        return 1
    fi
}

# Scale the demo applications so that pods spread across all nodes.
scale_demo_stacks() {
    local stack

    for stack in demo-go demo-php; do
        stack_is_enabled "$stack" || continue
        msg_warn "Scaling ${stack} to ${DEMO_REPLICAS} replicas..."
        kubectl_main scale deployment "$stack" --replicas="$DEMO_REPLICAS" -n "$stack"
        kubectl_main rollout status "deployment/${stack}" -n "$stack" --timeout="${ROLLOUT_TIMEOUT}s"
    done
}
