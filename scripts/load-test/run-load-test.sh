#!/usr/bin/env bash
# ---------------------------------------------------------------------------------------------------------------------
# Runner script for k6 /stats Load Test (38.5k - 41.2k RPS up to 46,313 RPS Peak)
# Milestone 3 (M3) - Thin Vertical Slice Verification
# ---------------------------------------------------------------------------------------------------------------------
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_DIR="${SCRIPT_DIR}/../../environments/perf-opt"

echo "================================================================================"
echo "    Nib-Barrel Gaming Infrastructure - /stats Load Test Runner (M3)             "
echo "================================================================================"

# Check if k6 is installed
if ! command -v k6 &> /dev/null; then
    echo "[WARN] 'k6' is not installed locally."
    echo "[INFO] You can install it via: sudo gpg -k && sudo apt-key ... or run via Docker:"
    echo "       docker run --rm -i --network=host -v ${SCRIPT_DIR}:/scripts grafana/k6 run /scripts/stats-load-test.js"
fi

# Fetch ALB DNS endpoints from Terraform state if not provided
if [[ -z "${API1_BASE_URL:-}" || -z "${API3_BASE_URL:-}" ]]; then
    if [[ -d "${ENV_DIR}" ]]; then
        echo "[INFO] Querying Terraform outputs from ${ENV_DIR}..."
        pushd "${ENV_DIR}" > /dev/null
        ALB_OUTPUT=$(terraform output -json stats_slice_alb_dns_names 2>/dev/null || echo "{}")
        popd > /dev/null

        API1_DNS=$(echo "${ALB_OUTPUT}" | jq -r '.api_1 // empty')
        API3_DNS=$(echo "${ALB_OUTPUT}" | jq -r '.api_3 // empty')

        if [[ -n "${API1_DNS}" && -n "${API3_DNS}" ]]; then
            export API1_BASE_URL="http://${API1_DNS}"
            export API3_BASE_URL="http://${API3_DNS}"
            echo "[INFO] Resolved endpoints from Terraform:"
            echo "       API #1 Target: ${API1_BASE_URL}"
            echo "       API #3 Target: ${API3_BASE_URL}"
        fi
    fi
fi

API1_BASE_URL="${API1_BASE_URL:-http://localhost:8080}"
API3_BASE_URL="${API3_BASE_URL:-http://localhost:8081}"

echo "[INFO] Configuration:"
echo "       - API #1 Base URL: ${API1_BASE_URL}"
echo "       - API #3 Base URL: ${API3_BASE_URL}"
echo "       - Target Peak RPS: 41,219 RPS (Surge to 46,313 RPS)"
echo "       - Test Script: ${SCRIPT_DIR}/stats-load-test.js"
echo "--------------------------------------------------------------------------------"

# Health Check verification
echo "[INFO] Probing targets health..."
curl -sf "${API1_BASE_URL}/healthz" > /dev/null && echo "  [OK] API #1 endpoint reachable" || echo "  [WARN] API #1 endpoint unreachable (will test anyway if mock)"
curl -sf "${API3_BASE_URL}/healthz" > /dev/null && echo "  [OK] API #3 endpoint reachable" || echo "  [WARN] API #3 endpoint unreachable (will test anyway if mock)"

echo "--------------------------------------------------------------------------------"
echo "[INFO] Starting k6 execution..."

if command -v k6 &> /dev/null; then
    k6 run \
        -e API1_BASE_URL="${API1_BASE_URL}" \
        -e API3_BASE_URL="${API3_BASE_URL}" \
        "${SCRIPT_DIR}/stats-load-test.js"
else
    docker run --rm -i --network=host \
        -e API1_BASE_URL="${API1_BASE_URL}" \
        -e API3_BASE_URL="${API3_BASE_URL}" \
        -v "${SCRIPT_DIR}:/scripts" \
        grafana/k6 run /scripts/stats-load-test.js
fi

echo "================================================================================"
echo "[SUCCESS] Load test run completed. Review Grafana Dashboard & CloudWatch metrics."
echo "================================================================================"
