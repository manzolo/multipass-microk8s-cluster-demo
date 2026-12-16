#!/bin/bash
#
# Logging, prerequisites and small Multipass helpers shared by every module.

NC=$'\033[0m'
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[0;33m'
BLUE=$'\033[0;34m'
CYAN=$'\033[0;36m'

# Set DEBUG=1 for verbose logging.
DEBUG="${DEBUG:-0}"

msg_info() { printf '%s\n' "${GREEN}${*}${NC}" >&2; }
msg_warn() { printf '%s\n' "${YELLOW}${*}${NC}" >&2; }
msg_error() { printf '%s\n' "${RED}${*}${NC}" >&2; }

msg_fatal() {
    msg_error "$*"
    exit 1
}

msg_debug() {
    [[ "$DEBUG" == "1" ]] || return 0
    printf '%s\n' "${CYAN}[DEBUG] ${*}${NC}" >&2
}

# Wait for a key, but only when someone is at the terminal.
press_any_key() {
    [[ -t 0 ]] || return 0
    read -n 1 -s -r -p "Press any key to continue..."
    echo
}

# Run a command and report the outcome with one of two messages.
# Usage: report "ok message" "error message" command [args...]
report() {
    local ok_message="$1"
    local error_message="$2"
    shift 2

    if "$@"; then
        msg_info "$ok_message"
    else
        msg_error "$error_message"
        return 1
    fi
}

check_command_exists() {
    local cmd="$1"
    command -v "$cmd" > /dev/null 2>&1 || msg_fatal "Required command not found: ${cmd}"
}

check_prerequisites() {
    msg_warn "Checking prerequisites..."
    check_command_exists multipass
    check_command_exists envsubst
    multipass version > /dev/null 2>&1 || msg_fatal "Multipass is installed but its daemon is not answering."
}

# Run a command with retries.
# Usage: retry_command <attempts> <delay_seconds> command [args...]
retry_command() {
    local attempts="$1"
    local delay="$2"
    local attempt
    shift 2

    for ((attempt = 1; attempt <= attempts; attempt++)); do
        "$@" && return 0
        msg_debug "Attempt ${attempt}/${attempts} failed: $*"
        ((attempt < attempts)) && sleep "$delay"
    done
    return 1
}

###############################################################################
# Multipass helpers. Instances are always matched by exact name.
###############################################################################

vm_exists() {
    multipass info "$1" > /dev/null 2>&1
}

# Print the state of an instance (Running, Stopped, ...) or nothing if missing.
vm_state() {
    multipass list --format csv 2> /dev/null | awk -F, -v name="$1" '$1 == name { print $2 }'
}

vm_is_running() {
    [[ "$(vm_state "$1")" == "Running" ]]
}

# Print the primary IPv4 address of an instance.
get_vm_ip() {
    multipass list --format csv 2> /dev/null | awk -F, -v name="$1" '$1 == name { print $3 }'
}

# Print the worker node instances (<prefix><number>), ordered by number.
list_worker_nodes() {
    multipass list --format csv 2> /dev/null |
        awk -F, -v prefix="$VM_NODE_PREFIX" '
            index($1, prefix) == 1 {
                suffix = substr($1, length(prefix) + 1)
                if (suffix ~ /^[0-9]+$/) print suffix, $1
            }' |
        sort -n | awk '{ print $2 }'
}

count_worker_nodes() {
    list_worker_nodes | wc -l
}

# Print the instances that form the cluster: DNS server, main node, workers.
list_cluster_vms() {
    local vm
    for vm in "$DNS_VM_NAME" "$VM_MAIN_NAME"; do
        vm_exists "$vm" && echo "$vm"
    done
    list_worker_nodes
}

# Print every instance this project may have created.
list_project_vms() {
    local vm
    list_cluster_vms
    for vm in "$LOAD_BALANCE_HOSTNAME" "$RANCHER_HOSTNAME" "$CLIENT_HOSTNAME"; do
        vm_exists "$vm" && echo "$vm"
    done
    return 0
}

# Run kubectl on the main node.
kubectl_main() {
    msg_debug "kubectl $*"
    multipass exec "$VM_MAIN_NAME" -- kubectl "$@"
}

###############################################################################
# Reports
###############################################################################

print_multipass_vm() {
    local line="-----------------------------------------------------------------------------------"
    local vm state ip vms=()

    mapfile -t vms < <(list_project_vms)
    printf '\n%s\n' "${BLUE}${line}${NC}"
    printf "${BLUE}%-22s | %-15s | %s${NC}\n" "VM Name" "IP" "Multipass Shell"
    printf '%s\n' "${BLUE}${line}${NC}"

    for vm in "${vms[@]}"; do
        state=$(vm_state "$vm")
        if [[ "$state" == "Running" ]]; then
            ip=$(get_vm_ip "$vm")
            printf "${GREEN}%-22s${NC} | ${YELLOW}%-15s${NC} | multipass shell %s\n" "$vm" "$ip" "$vm"
        else
            printf "${RED}%-22s${NC} | ${YELLOW}%-15s${NC} | ${RED}%s${NC}\n" "$vm" "N/A" "${state:-Unknown}"
        fi
    done
}

print_cluster_info() {
    local line="---------------------------------------------------------------"
    local name status version

    printf '\n%s\n' "${BLUE}${line}${NC}"
    printf "${BLUE}%-22s | %-15s | %s${NC}\n" "Node Name" "Status" "Version"
    printf '%s\n' "${BLUE}${line}${NC}"

    if vm_is_running "$VM_MAIN_NAME"; then
        while read -r name status _ _ version _; do
            [[ -n "$name" ]] || continue
            if [[ "$status" == "Ready" ]]; then
                printf "${GREEN}%-22s${NC} | ${GREEN}%-15s${NC} | %s\n" "$name" "$status" "$version"
            else
                printf "${RED}%-22s${NC} | ${RED}%-15s${NC} | %s\n" "$name" "$status" "$version"
            fi
        done < <(kubectl_main get nodes --no-headers 2> /dev/null || true)
    else
        printf '%s\n' "${YELLOW}${VM_MAIN_NAME} is not running. Kubernetes info not available.${NC}"
    fi

    printf '%s\n' "${BLUE}${line}${NC}"
}

print_service_table() {
    local line="------------------------------------------------------------------------------------"
    local ip name namespace nodeport

    printf '\n%s\n' "${BLUE}${line}${NC}"
    printf "${BLUE}%-20s | %-15s | %-10s | %s${NC}\n" "Service Name" "Namespace" "NodePort" "URL"
    printf '%s\n' "${BLUE}${line}${NC}"

    if vm_is_running "$VM_MAIN_NAME"; then
        ip=$(get_vm_ip "$VM_MAIN_NAME")
        while read -r name namespace nodeport; do
            [[ -n "$name" ]] || continue
            case "$namespace" in
                default | kube-system | kube-public | kube-node-lease) continue ;;
            esac
            [[ "$nodeport" =~ ^[0-9]+$ ]] || continue
            printf "%-20s | %-15s | %-10s | ${BLUE}http://%s:%s${NC}\n" "$name" "$namespace" "$nodeport" "$ip" "$nodeport"
        done < <(kubectl_main get services --all-namespaces --no-headers \
            -o 'custom-columns=NAME:.metadata.name,NAMESPACE:.metadata.namespace,NODEPORT:.spec.ports[0].nodePort' \
            2> /dev/null || true)
    else
        printf '%s\n' "${YELLOW}${VM_MAIN_NAME} is not running. Kubernetes info not available.${NC}"
    fi

    printf '%s\n\n' "${BLUE}${line}${NC}"
}

show_cluster_info() {
    print_multipass_vm
    print_cluster_info
    print_service_table
}
