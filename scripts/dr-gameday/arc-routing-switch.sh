#!/bin/bash
# arc-routing-switch.sh
# Skrypt przełączający ruch do regionu DR z użyciem Route 53 ARC.

set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "Użycie: $0 <routing_control_arn> <State (On|Off)>"
    exit 1
fi

CONTROL_ARN=$1
STATE=$2

aws route53-recovery-cluster update-routing-control-state \
    --routing-control-arn "$CONTROL_ARN" \
    --routing-control-state "$STATE"

echo "Przełączono stan ARC do: $STATE"
