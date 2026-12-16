#!/bin/bash
#
# Client VM management menu.

client_management() {
    local choice
    local options=(
        "Install" "Create the client VM (XFCE desktop, Firefox, RDP)"
        "Start" "Start the client VM"
        "RDP" "Open an RDP session with Remmina"
        "Stop" "Stop the client VM"
        "Remove" "Delete the client VM"
        "Back" "Return to the main menu"
    )

    while true; do
        choice=$(display_menu "Client Management" "${options[@]}")
        case "$choice" in
            "Install")
                menu_action "Client VM installed." "Error installing the client VM." client_vm_setup
                ;;
            "Start")
                menu_action "Client VM started." "Error starting the client VM." client_vm_start
                ;;
            "RDP")
                menu_action "RDP session opened." "Error opening the RDP session." client_vm_rdp
                ;;
            "Stop")
                menu_action "Client VM stopped." "Error stopping the client VM." client_vm_stop
                ;;
            "Remove")
                if confirm "Delete the client VM ${CLIENT_HOSTNAME}?"; then
                    menu_action "Client VM removed." "Error removing the client VM." client_vm_remove
                fi
                ;;
            *) break ;;
        esac
    done
}
