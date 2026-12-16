#!/bin/bash
#
# Interactive menu: the main interface to create and manage the cluster.

# shellcheck source=script/bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/script/bootstrap.sh"

# shellcheck source=script/menu/cluster.sh
source "${PROJECT_ROOT}/script/menu/cluster.sh"
# shellcheck source=script/menu/load_balancer.sh
source "${PROJECT_ROOT}/script/menu/load_balancer.sh"
# shellcheck source=script/menu/rancher.sh
source "${PROJECT_ROOT}/script/menu/rancher.sh"
# shellcheck source=script/menu/dns.sh
source "${PROJECT_ROOT}/script/menu/dns.sh"
# shellcheck source=script/menu/stack.sh
source "${PROJECT_ROOT}/script/menu/stack.sh"
# shellcheck source=script/menu/client.sh
source "${PROJECT_ROOT}/script/menu/client.sh"
# shellcheck source=script/menu/main.sh
source "${PROJECT_ROOT}/script/menu/main.sh"

check_command_exists multipass
check_command_exists whiptail

create_env_local
load_env_files

# The menu keeps running when an action fails: errors are reported, not fatal.
set +e
main_menu
