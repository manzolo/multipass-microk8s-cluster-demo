#!/bin/bash
#
# Main menu and helpers shared by the submenus.

# Show a whiptail menu and print the chosen entry.
# Usage: display_menu <title> <tag> <description> [<tag> <description>...]
display_menu() {
    local title="$1"
    shift
    whiptail --title "$title" --menu "Select an option:" 25 80 15 "$@" 3>&1 1>&2 2>&3
}

# Ask a yes/no question. Returns 0 on yes.
confirm() {
    whiptail --yesno "$1" 12 70
}

# Run an action, report its outcome, then wait for a key.
# Usage: menu_action "ok message" "error message" command [args...]
menu_action() {
    report "$@"
    press_any_key
}

uninstall_all() {
    if ! confirm "Uninstall everything?\n\nThis deletes the Kubernetes cluster, the DNS server, the load balancer, Rancher and the client VM."; then
        msg_info "Uninstall cancelled."
        return 0
    fi
    menu_action "Everything removed." "Error while removing the VMs." ./destroy_kube_vms.sh --yes --all
}

main_menu() {
    local choice
    local options=(
        "Cluster Management" "Create, start, stop, scale and destroy the cluster"
        "DNS Management" "Manage the local cluster DNS server"
        "Load Balancer Management" "Manage the NGINX load balancer"
        "Rancher Management" "Manage Rancher"
        "Stack Management" "Deploy and inspect stacks (MariaDB, ELK, MongoDB, ...)"
        "Client Management" "Desktop VM to browse the cluster over RDP"
        "Show Cluster" "Show VMs, nodes and exposed services"
        "Verify Cluster" "Run the health checks"
        "Uninstall All" "Destroy cluster, load balancer and Rancher"
        "Exit" "Exit the program"
    )

    while true; do
        choice=$(display_menu "Kubernetes Cluster Management" "${options[@]}")
        case "$choice" in
            "Cluster Management") cluster_management ;;
            "DNS Management") dns_management ;;
            "Load Balancer Management") load_balancer_management ;;
            "Rancher Management") rancher_management ;;
            "Stack Management") stack_and_env_management ;;
            "Client Management") client_management ;;
            "Show Cluster")
                show_cluster_info
                press_any_key
                ;;
            "Verify Cluster")
                verify_cluster
                press_any_key
                ;;
            "Uninstall All") uninstall_all ;;
            *) break ;;
        esac
    done
}
