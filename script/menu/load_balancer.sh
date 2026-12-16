#!/bin/bash
#
# Load balancer management menu.

load_balancer_management() {
    local choice
    local options=(
        "Create Nginx Load Balancer" "Create the load balancer VM"
        "Refresh Nginx Configuration" "Regenerate the upstreams after adding or removing nodes"
        "Start Nginx Load Balancer" "Start the load balancer VM"
        "Stop Nginx Load Balancer" "Stop the load balancer VM"
        "Destroy Nginx Load Balancer" "Delete the load balancer VM"
        "Shell on ${LOAD_BALANCE_HOSTNAME}" "Open a shell on the load balancer"
        "Back" "Return to main menu"
    )

    while true; do
        choice=$(display_menu "Load Balancer Management" "${options[@]}")
        case "$choice" in
            "Create Nginx Load Balancer")
                menu_action "Load balancer created." "Error creating the load balancer." create_nginx_lb
                ;;
            "Refresh Nginx Configuration")
                menu_action "Load balancer configuration refreshed." "Error refreshing the configuration." refresh_nginx_lb
                ;;
            "Start Nginx Load Balancer")
                menu_action "Load balancer started." "Error starting the load balancer." multipass start "$LOAD_BALANCE_HOSTNAME"
                ;;
            "Stop Nginx Load Balancer")
                menu_action "Load balancer stopped." "Error stopping the load balancer." multipass stop "$LOAD_BALANCE_HOSTNAME"
                ;;
            "Destroy Nginx Load Balancer")
                if confirm "Delete the load balancer VM ${LOAD_BALANCE_HOSTNAME}?"; then
                    menu_action "Load balancer removed." "Error removing the load balancer." destroy_nginx_lb
                fi
                ;;
            "Shell on ${LOAD_BALANCE_HOSTNAME}")
                multipass shell "$LOAD_BALANCE_HOSTNAME"
                ;;
            *) break ;;
        esac
    done
}
