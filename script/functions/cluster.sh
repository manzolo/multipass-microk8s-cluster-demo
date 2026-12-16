#!/bin/bash
#
# Cluster lifecycle (create, start, stop, destroy) and health verification.

create_cluster() {
    local stacks_ok=true
    local vm workers

    check_prerequisites
    validate_config

    # Nothing is ever overwritten: every name the cluster needs must be free.
    for vm in "$DNS_VM_NAME" "$VM_MAIN_NAME" "$NODE_TEMPLATE"; do
        if vm_exists "$vm"; then
            msg_error "The instance ${vm} already exists."
            msg_fatal "Destroy the previous cluster (./destroy_kube_vms.sh) or change the name in .env.local."
        fi
    done
    if (($(count_worker_nodes) > 0)); then
        msg_fatal "Worker instances (${VM_NODE_PREFIX}N) already exist. Destroy them first: ./destroy_kube_vms.sh"
    fi

    msg_info "=== Creating the DNS server ==="
    create_dns_server || return 1

    msg_info "=== Creating the main node ==="
    main_vm_setup || return 1
    k8s_vm_save_template || return 1

    msg_info "=== Adding ${INSTANCES} worker node(s) ==="
    add_node "$INSTANCES" || return 1
    restart_microk8s_nodes || return 1

    workers=$(count_worker_nodes)
    if [[ "$workers" -ne "$INSTANCES" ]]; then
        msg_error "Expected ${INSTANCES} worker node(s), found ${workers}."
        return 1
    fi

    msg_info "=== Enabling metrics-server (kubectl top) ==="
    multipass exec "$VM_MAIN_NAME" -- sudo microk8s enable metrics-server > /dev/null ||
        msg_warn "metrics-server could not be enabled: 'kubectl top' will not work."

    generate_main_vm_motd
    deploy_enabled_stacks || stacks_ok=false
    scale_demo_stacks || stacks_ok=false

    # The checks below include the metrics API: on a slow host it is still starting here
    wait_for_metrics_api || msg_warn "The metrics API is not available yet: 'kubectl top' may fail for a while."

    show_cluster_info
    verify_cluster || stacks_ok=false

    msg_warn "Open a shell on the main node with: multipass shell ${VM_MAIN_NAME}"
    [[ "$stacks_ok" == "true" ]]
}

# Wait until metrics-server serves the metrics API (the APIService reports Available).
wait_for_metrics_api() {
    msg_info "Waiting for the metrics API..."
    kubectl_main wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io \
        --timeout="${ROLLOUT_TIMEOUT}s" > /dev/null
}

destroy_cluster() {
    local vm targets=()

    msg_warn "=== Removing the cluster VMs ==="
    mapfile -t targets < <(list_worker_nodes)
    targets+=("$VM_MAIN_NAME" "$NODE_TEMPLATE" "$CLIENT_HOSTNAME" "$DNS_VM_NAME")
    for vm in "${targets[@]}"; do
        remove_vm "$vm" || true
    done
    msg_info "Cluster removed."
}

start_cluster() {
    local vms=()

    mapfile -t vms < <(list_cluster_vms)
    if ((${#vms[@]} == 0)); then
        msg_error "No cluster VM found. Create the cluster first."
        return 1
    fi

    multipass start "${vms[@]}" || return 1
    wait_for_microk8s_ready "$VM_MAIN_NAME" || return 1
    msg_info "All cluster VMs started."
}

stop_cluster() {
    local vms=() vm

    mapfile -t vms < <(list_cluster_vms)
    if ((${#vms[@]} == 0)); then
        msg_error "No cluster VM found."
        return 1
    fi

    for vm in "${vms[@]}"; do
        vm_is_running "$vm" || continue
        stop_vm "$vm" || return 1
    done
    msg_info "All cluster VMs stopped."
}

###############################################################################
# Verification
###############################################################################

_check_pass() { printf '  %s %s\n' "${GREEN}PASS${NC}" "$*"; }
_check_fail() { printf '  %s %s\n' "${RED}FAIL${NC}" "$*"; }

# True when a TCP port answers.
tcp_port_open() {
    # shellcheck disable=SC2016  # expanded by the inner shell
    timeout 5 bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$1" "$2" 2> /dev/null
}

# Print the pods whose address is outside the Calico block of their node.
# Such pods run, but the other nodes cannot reach them.
list_misplaced_pods() {
    # shellcheck disable=SC2016  # expanded on the node, not here
    multipass exec "$VM_MAIN_NAME" -- bash -c '
        set -o pipefail
        {
            kubectl get blockaffinities.crd.projectcalico.org --no-headers \
                -o "custom-columns=KIND:.kind,NODE:.spec.node,CIDR:.spec.cidr" || exit 1
            kubectl get pods --all-namespaces --no-headers --field-selector=status.phase=Running \
                -o "custom-columns=KIND:.kind,NODE:.spec.nodeName,IP:.status.podIP,HOSTNET:.spec.hostNetwork,NAME:.metadata.name" || exit 1
        } | awk "
            function ip2int(ip,  o) { split(ip, o, \".\"); return ((o[1] * 256 + o[2]) * 256 + o[3]) * 256 + o[4] }
            \$1 == \"BlockAffinity\" {
                split(\$3, c, \"/\"); size = 2 ^ (32 - c[2])
                count[\$2]++; base[\$2, count[\$2]] = int(ip2int(c[1]) / size) * size; span[\$2, count[\$2]] = size
            }
            \$1 == \"Pod\" && \$4 != \"true\" && \$3 ~ /^[0-9.]+\$/ {
                found = 0; address = ip2int(\$3)
                for (i = 1; i <= count[\$2]; i++)
                    if (address >= base[\$2, i] && address < base[\$2, i] + span[\$2, i]) found = 1
                if (!found) print \$5 \" (\" \$3 \" on \" \$2 \")\"
            }"
    ' 2> /dev/null
}

# Check VMs, nodes, pod network, DNS records and every enabled stack.
# Returns 0 only if every check passed.
verify_cluster() {
    local failures=0
    local vm ip resolved expected ready nodes stack port ports main_ip misplaced unavailable

    echo
    msg_info "=== Verifying the cluster ==="

    echo "Virtual machines:"
    for vm in $(list_cluster_vms); do
        if vm_is_running "$vm"; then
            _check_pass "${vm} is running"
        else
            _check_fail "${vm} is $(vm_state "$vm")"
            failures=$((failures + 1))
        fi
    done

    if ! vm_is_running "$VM_MAIN_NAME"; then
        _check_fail "${VM_MAIN_NAME} is not running: nothing else can be checked"
        return 1
    fi
    main_ip=$(get_vm_ip "$VM_MAIN_NAME")

    echo "Kubernetes nodes:"
    expected=$(($(count_worker_nodes) + 1))
    ready=0
    if nodes=$(kubectl_main get nodes --no-headers 2> /dev/null); then
        ready=$(awk '$2 == "Ready"' <<< "$nodes" | wc -l)
    fi
    if [[ "$ready" -eq "$expected" ]]; then
        _check_pass "${ready}/${expected} nodes Ready"
    else
        _check_fail "${ready}/${expected} nodes Ready"
        failures=$((failures + 1))
    fi

    echo "Pod network:"
    if ! misplaced=$(list_misplaced_pods); then
        _check_fail "could not read the pod addresses"
        failures=$((failures + 1))
    elif [[ -z "$misplaced" ]]; then
        _check_pass "every pod address belongs to the block of its node"
    else
        _check_fail "pods with an address of another node: ${misplaced//$'\n'/, }"
        failures=$((failures + 1))
    fi
    if ! unavailable=$(kubectl_main get apiservices --no-headers 2> /dev/null); then
        _check_fail "could not read the Kubernetes API services"
        failures=$((failures + 1))
    elif unavailable=$(awk '$3 != "True" { print $1 }' <<< "$unavailable") && [[ -z "$unavailable" ]]; then
        _check_pass "all Kubernetes API services available"
    else
        _check_fail "API services not available: ${unavailable//$'\n'/, }"
        failures=$((failures + 1))
    fi

    echo "DNS records (.${DNS_SUFFIX}):"
    for vm in $(list_cluster_vms); do
        ip=$(get_vm_ip "$vm")
        resolved=$(multipass exec "$VM_MAIN_NAME" -- getent hosts "${vm}.${DNS_SUFFIX}" 2> /dev/null | awk '{ print $1; exit }' || true)
        if [[ -n "$ip" && "$resolved" == "$ip" ]]; then
            _check_pass "${vm}.${DNS_SUFFIX} -> ${ip}"
        else
            _check_fail "${vm}.${DNS_SUFFIX} -> ${resolved:-no answer} (expected ${ip:-unknown})"
            failures=$((failures + 1))
        fi
    done

    echo "Application stacks:"
    for stack in $(list_enabled_stacks); do
        if wait_stack_ready "$stack" 30 > /dev/null 2>&1; then
            _check_pass "${stack}: workloads available"
        else
            _check_fail "${stack}: workloads not available"
            failures=$((failures + 1))
            continue
        fi

        if ! ports=$(kubectl_main get services -n "$stack" \
            -o 'jsonpath={range .items[*].spec.ports[*]}{.nodePort}{"\n"}{end}' 2> /dev/null); then
            _check_fail "${stack}: could not read the services"
            failures=$((failures + 1))
            continue
        fi
        for port in $ports; do
            if tcp_port_open "$main_ip" "$port"; then
                _check_pass "${stack}: ${main_ip}:${port} answers"
            else
                _check_fail "${stack}: ${main_ip}:${port} does not answer"
                failures=$((failures + 1))
            fi
        done
    done
    [[ -n "$(list_enabled_stacks)" ]] || echo "  (no stack enabled)"

    echo
    if ((failures > 0)); then
        msg_error "Verification failed: ${failures} check(s) did not pass."
        return 1
    fi
    msg_info "Verification passed: the cluster is healthy."
}
