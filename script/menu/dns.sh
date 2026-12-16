#!/bin/bash
#
# DNS management menu.

dns_management() {
    local choice
    local options=(
        "Add DNS Configuration" "Resolve *.${DNS_SUFFIX} on this host through the cluster DNS (sudo)"
        "Remove DNS Configuration" "Remove that configuration from this host (sudo)"
        "Start DNS server" "Start the cluster DNS server"
        "Stop DNS server" "Stop the cluster DNS server"
        "Shell on ${DNS_VM_NAME}" "Open a shell on the DNS server"
        "Back" "Return to main menu"
    )

    while true; do
        choice=$(display_menu "DNS Management" "${options[@]}")
        case "$choice" in
            "Add DNS Configuration")
                add_dns_to_host
                press_any_key
                ;;
            "Remove DNS Configuration")
                remove_dns_from_host
                press_any_key
                ;;
            "Start DNS server")
                menu_action "DNS server started." "Error starting the DNS server." multipass start "$DNS_VM_NAME"
                ;;
            "Stop DNS server")
                menu_action "DNS server stopped." "Error stopping the DNS server." multipass stop "$DNS_VM_NAME"
                ;;
            "Shell on ${DNS_VM_NAME}")
                multipass shell "$DNS_VM_NAME"
                ;;
            *) break ;;
        esac
    done
}
