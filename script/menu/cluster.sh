#!/bin/bash
#
# Cluster management menu.

# Ask which worker node to remove, then remove it.
remove_node_dialog() {
    local nodes=() menu_items=() node selected volumes question

    mapfile -t nodes < <(list_worker_nodes)
    if ((${#nodes[@]} == 0)); then
        msg_warn "No worker node found."
        return 0
    fi

    for node in "${nodes[@]}"; do
        menu_items+=("$node" "Status: $(vm_state "$node")")
    done

    selected=$(whiptail --title "Remove Cluster Node" --menu \
        "Worker nodes: ${#nodes[@]}\n\nThe selected node will be cordoned, drained, removed from the cluster and its VM deleted." \
        20 80 10 "${menu_items[@]}" 3>&1 1>&2 2>&3) || {
        msg_info "Node removal cancelled."
        return 0
    }

    local force=()
    if ! volumes=$(list_node_volumes "$selected"); then
        msg_error "Could not list the volumes on ${selected}: not removing it."
        return 1
    fi
    question="Remove node ${selected}?"
    if [[ -n "$volumes" ]]; then
        force=(--force)
        question+="\n\nWARNING: it holds the data of:\n${volumes}\n\nThose volumes will be lost and their pods will stay Pending."
    fi
    if ! whiptail --yesno "$question" 18 70; then
        msg_info "Node removal cancelled."
        return 0
    fi

    report "Node ${selected} removed." "Failed to remove node ${selected}." remove_node "$selected" "${force[@]}"
}

cluster_management() {
    local choice
    local options=(
        "Create Cluster" "Create the Kubernetes cluster"
        "Start Cluster" "Start the cluster VMs"
        "Stop Cluster" "Stop the cluster VMs"
        "Shell on ${VM_MAIN_NAME}" "Open a shell on the main node"
        "Add Cluster Node" "Add a worker node"
        "Remove Cluster Node" "Drain and delete a worker node"
        "Restore Cluster Health" "Restart MicroK8s on the nodes that are not Ready"
        "Destroy Cluster" "Delete the cluster VMs"
        "Back" "Return to main menu"
    )

    while true; do
        choice=$(display_menu "Cluster Management" "${options[@]}")
        case "$choice" in
            "Create Cluster")
                menu_action "Cluster creation done." "Error during cluster creation." ./create_kube_vms.sh
                ;;
            "Destroy Cluster")
                if confirm "Destroy the cluster?\n\nAll cluster VMs will be deleted for good."; then
                    menu_action "Cluster destruction done." "Error during cluster destruction." ./destroy_kube_vms.sh --yes
                fi
                ;;
            "Start Cluster")
                if report "Cluster startup done." "Error during cluster startup." start_cluster; then
                    restart_microk8s_nodes
                fi
                show_cluster_info
                press_any_key
                ;;
            "Stop Cluster")
                report "Cluster shutdown done." "Error during cluster shutdown." stop_cluster
                show_cluster_info
                press_any_key
                ;;
            "Shell on ${VM_MAIN_NAME}")
                multipass shell "$VM_MAIN_NAME"
                ;;
            "Add Cluster Node")
                report "Node addition done." "Error during node addition." add_node 1
                show_cluster_info
                press_any_key
                ;;
            "Remove Cluster Node")
                remove_node_dialog
                show_cluster_info
                press_any_key
                ;;
            "Restore Cluster Health")
                restart_microk8s_nodes
                show_cluster_info
                press_any_key
                ;;
            *) break ;;
        esac
    done
}
