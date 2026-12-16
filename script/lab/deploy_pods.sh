#!/bin/bash
#
# Lab: scale the demo-go deployment up in steps and watch the pods spread
# across the nodes.
# Usage: script/lab/deploy_pods.sh [max_replicas] [step]     (default: 20 10)

# shellcheck source=script/bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/../bootstrap.sh"

max_replicas="${1:-20}"
step="${2:-10}"

if ! [[ "$max_replicas" =~ ^[1-9][0-9]*$ && "$step" =~ ^[1-9][0-9]*$ ]]; then
    msg_fatal "Usage: $(basename "$0") [max_replicas] [step]"
fi

for ((replicas = step; replicas <= max_replicas; replicas += step)); do
    msg_warn "Scaling demo-go to ${replicas} replicas..."
    kubectl_main scale deployment demo-go --replicas="$replicas" -n demo-go
    kubectl_main rollout status deployment/demo-go -n demo-go --timeout="${ROLLOUT_TIMEOUT}s"
    kubectl_main get pods -o wide -n demo-go
done
