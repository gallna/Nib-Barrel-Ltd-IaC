#!/bin/bash
# dr-failover.sh
# Skrypt do inicjowania failoveru bazy danych Aurora do regionu eu-west-1.
# Wymaga podania id klastra globalnego.

set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "Użycie: $0 <global_cluster_identifier>"
    exit 1
fi

GLOBAL_CLUSTER_ID=$1
DR_REGION="eu-west-1"
TARGET_CLUSTER_ARN=$(aws rds describe-db-clusters --region ${DR_REGION} --query "DBClusters[?GlobalClusterIdentifier=='${GLOBAL_CLUSTER_ID}'].DBClusterArn" --output text)

if [ -z "$TARGET_CLUSTER_ARN" ] || [ "$TARGET_CLUSTER_ARN" == "None" ]; then
    echo "Błąd: Nie znaleziono docelowego klastra w regionie ${DR_REGION} dla ${GLOBAL_CLUSTER_ID}"
    exit 1
fi

echo "Inicjowanie failoveru do regionu ${DR_REGION} dla klastra docelowego: ${TARGET_CLUSTER_ARN}..."

# Z użyciem AWS Systems Manager Automation lub bezpośrednio CLI:
aws rds failover-global-cluster \
    --region ${DR_REGION} \
    --global-cluster-identifier "${GLOBAL_CLUSTER_ID}" \
    --target-db-cluster-identifier "${TARGET_CLUSTER_ARN}"

echo "Rozpoczęto failover. Monitoruj status w konsoli AWS."
