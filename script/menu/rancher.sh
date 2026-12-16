#!/bin/bash
#
# Rancher management menu.

rancher_management() {
    local choice
    local options=(
        "Create Rancher" "Create the Rancher VM"
        "Start Rancher" "Start the Rancher VM"
        "Stop Rancher" "Stop the Rancher VM"
        "Destroy Rancher" "Delete the Rancher VM"
        "Shell on ${RANCHER_HOSTNAME}" "Open a shell on the Rancher VM"
        "Back" "Return to main menu"
    )

    while true; do
        choice=$(display_menu "Rancher Management" "${options[@]}")
        case "$choice" in
            "Create Rancher")
                menu_action "Rancher created." "Error creating Rancher." create_rancher
                ;;
            "Start Rancher")
                menu_action "Rancher started." "Error starting Rancher." multipass start "$RANCHER_HOSTNAME"
                ;;
            "Stop Rancher")
                menu_action "Rancher stopped." "Error stopping Rancher." multipass stop "$RANCHER_HOSTNAME"
                ;;
            "Destroy Rancher")
                if confirm "Delete the Rancher VM ${RANCHER_HOSTNAME}?"; then
                    menu_action "Rancher removed." "Error removing Rancher." destroy_rancher
                fi
                ;;
            "Shell on ${RANCHER_HOSTNAME}")
                multipass shell "$RANCHER_HOSTNAME"
                ;;
            *) break ;;
        esac
    done
}
