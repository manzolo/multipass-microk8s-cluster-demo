#!/bin/bash
#
# Shared bootstrap for every entry point. Source it, do not execute it.
#
# It moves to the project root (so the scripts work from any directory),
# enables strict mode, then loads the function library and the configuration.

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_DIR="${PROJECT_ROOT}/config"
cd "$PROJECT_ROOT"

# shellcheck source=script/functions/common.sh
source "${PROJECT_ROOT}/script/functions/common.sh"
# shellcheck source=script/functions/load_env.sh
source "${PROJECT_ROOT}/script/functions/load_env.sh"
# shellcheck source=script/functions/vm.sh
source "${PROJECT_ROOT}/script/functions/vm.sh"
# shellcheck source=script/functions/dns.sh
source "${PROJECT_ROOT}/script/functions/dns.sh"
# shellcheck source=script/functions/node.sh
source "${PROJECT_ROOT}/script/functions/node.sh"
# shellcheck source=script/functions/stack.sh
source "${PROJECT_ROOT}/script/functions/stack.sh"
# shellcheck source=script/functions/cluster.sh
source "${PROJECT_ROOT}/script/functions/cluster.sh"
# shellcheck source=script/functions/nginx.sh
source "${PROJECT_ROOT}/script/functions/nginx.sh"
# shellcheck source=script/functions/rancher.sh
source "${PROJECT_ROOT}/script/functions/rancher.sh"
# shellcheck source=script/functions/motd.sh
source "${PROJECT_ROOT}/script/functions/motd.sh"

validate_config
