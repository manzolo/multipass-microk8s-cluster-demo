#!/bin/bash
#
# Configuration loading.
#
# Precedence, lowest to highest:
#   1. built-in defaults (bottom of this file)
#   2. .env            project defaults, committed
#   3. .env.local      local overrides, not committed
#   4. variables already exported in the calling shell
#
# Example: UBUNTU_VERSION=26.04 MICROK8S_VERSION=1.37 ./create_kube_vms.sh

# Create .env.local with a small demo selection the first time the project runs.
create_env_local() {
    local env_file="${PROJECT_ROOT}/.env.local"

    [[ -f "$env_file" ]] && return 0

    cat > "$env_file" <<'ENV'
DEPLOY_DEMO_GO=true
DEPLOY_DEMO_PHP=true
DEPLOY_STATIC_SITE=true
DEPLOY_MARIADB=true
ENV
    msg_info "Created .env.local with the default demo stacks."
}

# Read .env and .env.local without overriding what the caller exported.
load_env_files() {
    local preset=() name entry

    for name in $(compgen -e); do
        case "$name" in
            UBUNTU_VERSION | MICROK8S_VERSION | INSTANCES | MAIN_CPU | MAIN_RAM | MAIN_HDD_GB | \
                VM_MAIN_NAME | VM_NODE_PREFIX | DNS_VM_NAME | DNS_SUFFIX | LOAD_BALANCE_HOSTNAME | \
                RANCHER_HOSTNAME | CLIENT_HOSTNAME | RANCHER_VERSION | RANCHER_UBUNTU_VERSION | \
                NODE_TEMPLATE | FORCE_STOP_VM | READY_TIMEOUT | ROLLOUT_TIMEOUT | DEMO_REPLICAS | DEPLOY_*)
                preset+=("${name}=${!name}")
                ;;
        esac
    done

    set -a
    # shellcheck source=/dev/null
    [[ -f "${PROJECT_ROOT}/.env" ]] && source "${PROJECT_ROOT}/.env"
    # shellcheck source=/dev/null
    [[ -f "${PROJECT_ROOT}/.env.local" ]] && source "${PROJECT_ROOT}/.env.local"
    set +a

    for entry in "${preset[@]}"; do
        export "${entry?}"
    done
}

load_env_files

# Built-in defaults.
: "${UBUNTU_VERSION:=24.04}"
: "${MICROK8S_VERSION:=1.35}"
: "${INSTANCES:=2}"
: "${MAIN_CPU:=2}"
: "${MAIN_RAM:=2Gb}"
: "${MAIN_HDD_GB:=10Gb}"
: "${VM_MAIN_NAME:=k8s-main}"
: "${VM_NODE_PREFIX:=k8s-node}"
: "${DNS_VM_NAME:=k8s-dns-server}"
: "${DNS_SUFFIX:=loc}"
: "${LOAD_BALANCE_HOSTNAME:=nginx-lb}"
: "${RANCHER_HOSTNAME:=rancher}"
: "${CLIENT_HOSTNAME:=k8s-client}"
: "${RANCHER_VERSION:=v2.10.2}"
: "${RANCHER_UBUNTU_VERSION:=22.04}"
: "${NODE_TEMPLATE:=template-node-cluster}"
: "${FORCE_STOP_VM:=false}"
# Seconds to wait for MicroK8s to become ready on a node.
: "${READY_TIMEOUT:=600}"
# Seconds to wait for the workloads of a stack to become available.
: "${ROLLOUT_TIMEOUT:=300}"
# Replicas the demo applications are scaled to once the cluster is up.
: "${DEMO_REPLICAS:=6}"

validate_config() {
    [[ "$INSTANCES" =~ ^[0-9]+$ ]] || msg_fatal "INSTANCES must be a number, got: ${INSTANCES}"
    [[ "$MAIN_CPU" =~ ^[1-9][0-9]*$ ]] || msg_fatal "MAIN_CPU must be a positive number, got: ${MAIN_CPU}"
    [[ "$READY_TIMEOUT" =~ ^[0-9]+$ ]] || msg_fatal "READY_TIMEOUT must be a number of seconds, got: ${READY_TIMEOUT}"
    [[ "$ROLLOUT_TIMEOUT" =~ ^[0-9]+$ ]] || msg_fatal "ROLLOUT_TIMEOUT must be a number of seconds, got: ${ROLLOUT_TIMEOUT}"
    local name value seen=" "
    for name in DNS_VM_NAME VM_MAIN_NAME NODE_TEMPLATE LOAD_BALANCE_HOSTNAME RANCHER_HOSTNAME CLIENT_HOSTNAME VM_NODE_PREFIX; do
        value="${!name}"
        [[ "$value" =~ ^[A-Za-z][A-Za-z0-9-]*$ ]] || msg_fatal "${name} is not a valid instance name: ${value}"
        [[ "$seen" != *" ${value} "* ]] || msg_fatal "${name}=${value} is already used by another instance name."
        seen+="${value} "
    done
    [[ "$DNS_SUFFIX" =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] || msg_fatal "DNS_SUFFIX is not a valid domain: ${DNS_SUFFIX}"
}
