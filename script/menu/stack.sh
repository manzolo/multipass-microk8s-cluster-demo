#!/bin/bash
#
# Stack management menu: inspect the stacks and switch them on and off.

# Turn "demo-go" into "Demo Go".
stack_title() {
    local word title=""
    for word in ${1//-/ }; do
        title+="${word^} "
    done
    echo "${title% }"
}

require_main_node() {
    if ! vm_is_running "$VM_MAIN_NAME"; then
        msg_error "${VM_MAIN_NAME} is not running. Start the cluster first."
        return 1
    fi
}

scale_stack_dialog() {
    local namespace="$1"
    local deployment replicas

    deployment=$(kubectl_main get deployments -n "$namespace" -o 'jsonpath={.items[0].metadata.name}' 2> /dev/null)
    if [[ -z "$deployment" ]]; then
        msg_error "No deployment found in namespace ${namespace}."
        return 1
    fi

    replicas=$(whiptail --inputbox "Replicas for ${deployment}:" 10 60 3>&1 1>&2 2>&3) || return 0
    if ! [[ "$replicas" =~ ^[0-9]+$ ]]; then
        msg_error "Not a number: ${replicas}"
        return 1
    fi

    report "Scaled ${deployment} to ${replicas} replicas." "Failed to scale ${deployment}." \
        kubectl_main scale deployment "$deployment" --replicas="$replicas" -n "$namespace"
}

# Menu for one stack.
manage_stack() {
    local namespace="$1"
    local title choice pod
    local options=(
        "Check Status" "Show all the resources of the stack"
        "View Pod Logs" "Show the logs of the first pod"
        "Restart Stack" "Restart all the deployments"
        "Scale Stack" "Change the number of replicas"
        "View Exposed Services" "Show services and ingresses"
        "Describe Stack" "Show the details of the deployments"
        "Monitor Resource Usage" "Show CPU and memory of the pods"
        "Back" "Return to the previous menu"
    )

    title=$(stack_title "$namespace")
    while true; do
        choice=$(display_menu "${title} Stack" "${options[@]}")
        case "$choice" in
            "" | "Back") break ;;
        esac
        if ! require_main_node; then
            press_any_key
            continue
        fi

        case "$choice" in
            "Check Status")
                kubectl_main get all -o wide -n "$namespace"
                ;;
            "View Pod Logs")
                pod=$(kubectl_main get pods -n "$namespace" -o name 2> /dev/null | head -n 1)
                if [[ -n "$pod" ]]; then
                    kubectl_main logs "$pod" -n "$namespace" --tail=200
                else
                    msg_info "No pods found in namespace ${namespace}."
                fi
                ;;
            "Restart Stack")
                report "Deployments restarted." "Failed to restart the deployments." \
                    kubectl_main rollout restart deployment -n "$namespace"
                ;;
            "Scale Stack")
                scale_stack_dialog "$namespace"
                ;;
            "View Exposed Services")
                kubectl_main get ingress,svc -n "$namespace"
                ;;
            "Describe Stack")
                kubectl_main describe deployment -n "$namespace"
                ;;
            "Monitor Resource Usage")
                report "Done." "Metrics not available yet (metrics-server needs a minute after the cluster starts)." \
                    kubectl_main top pod -n "$namespace"
                ;;
        esac
        press_any_key
    done
}

# Menu listing every stack.
stack_management() {
    local options=() stack choice

    for stack in $(list_stacks); do
        options+=("$stack" "Manage the $(stack_title "$stack") stack")
    done
    options+=("Back" "Return to the previous menu")

    while true; do
        choice=$(display_menu "Stack Management" "${options[@]}")
        case "$choice" in
            "" | "Back") break ;;
            *) manage_stack "$choice" ;;
        esac
    done
}

# Write KEY=value in .env.local, replacing a previous value.
set_env_local() {
    local key="$1"
    local value="$2"
    local file="${PROJECT_ROOT}/.env.local"

    touch "$file"
    if grep -q "^${key}=" "$file"; then
        sed -i "s/^${key}=.*/${key}=${value}/" "$file"
    else
        echo "${key}=${value}" >> "$file"
    fi
    export "${key}=${value}"
}

# Switch a stack on or off: update .env.local and apply or delete it on the cluster.
toggle_stack() {
    local stack="$1"
    local var

    var=$(stack_deploy_var "$stack")

    if stack_is_enabled "$stack"; then
        set_env_local "$var" "false"
        msg_info "${var}=false"
        if vm_is_running "$VM_MAIN_NAME"; then
            sync_stack_manifests
            report "Stack ${stack} removed." "Failed to remove stack ${stack}." delete_stack "$stack"
        fi
    else
        set_env_local "$var" "true"
        msg_info "${var}=true"
        if vm_is_running "$VM_MAIN_NAME"; then
            sync_stack_manifests
            deploy_stack "$stack"
        fi
    fi

    if ! vm_is_running "$VM_MAIN_NAME"; then
        msg_info "${VM_MAIN_NAME} is not running: only .env.local was updated."
    fi
    press_any_key
}

# Menu to enable and disable the stacks.
env_management() {
    local options stack choice state

    while true; do
        options=()
        for stack in $(list_stacks); do
            state="off"
            stack_is_enabled "$stack" && state="ON"
            options+=("$stack" "$state")
        done
        options+=("Back" "Return to the previous menu")

        choice=$(display_menu "Enable / disable stacks (saved in .env.local)" "${options[@]}")
        case "$choice" in
            "" | "Back") break ;;
            *) toggle_stack "$choice" ;;
        esac
    done
}

stack_and_env_management() {
    local choice
    local options=(
        "Stack Management" "Inspect and operate the deployed stacks"
        "Enable / Disable Stacks" "Deploy or remove a stack"
        "Back" "Return to the main menu"
    )

    while true; do
        choice=$(display_menu "Stack Management" "${options[@]}")
        case "$choice" in
            "Stack Management") stack_management ;;
            "Enable / Disable Stacks") env_management ;;
            *) break ;;
        esac
    done
}
