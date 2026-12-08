#!/usr/bin/env bash
# ---------------------------------------------------------------------------------------------------------------------
# Runner script for k6 Load Tests:
# - Mode 'full' (M4): 46 313 Peak RPS Full Compute Envelope (all 13 services across 5 clusters)
# - Mode 'stats' (M3): 41 219 Peak RPS Thin Vertical Slice (/stats on API #1 & API #3)
# ---------------------------------------------------------------------------------------------------------------------
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_DIR="${SCRIPT_DIR}/../../environments/perf-opt"

TEST_MODE="${TEST_MODE:-full}" # 'full' or 'stats'

echo "================================================================================"
echo "    Nib-Barrel Gaming Infrastructure - Load Test Runner (${TEST_MODE^^} MODE)   "
echo "================================================================================"

# Check if k6 is installed
if ! command -v k6 &> /dev/null; then
    echo "[INFO] 'k6' is not installed locally. Using Docker container for test runner."
fi

# Fetch ALB DNS endpoints from Terraform state if not provided
if [[ -d "${ENV_DIR}" ]]; then
    echo "[INFO] Querying Terraform outputs from ${ENV_DIR}..."
    pushd "${ENV_DIR}" > /dev/null
    ALL_ALB_OUTPUT=$(terraform output -json all_alb_dns_names 2>/dev/null || terraform output -json stats_slice_alb_dns_names 2>/dev/null || echo "{}")
    popd > /dev/null

    API1_DNS=$(echo "${ALL_ALB_OUTPUT}" | jq -r '.api_1 // empty')
    API2_DNS=$(echo "${ALL_ALB_OUTPUT}" | jq -r '.api_2 // empty')
    API3_DNS=$(echo "${ALL_ALB_OUTPUT}" | jq -r '.api_3 // empty')
    API4_DNS=$(echo "${ALL_ALB_OUTPUT}" | jq -r '.api_4 // empty')
    WEB_DNS=$(echo "${ALL_ALB_OUTPUT}" | jq -r '.web // empty')

    if [[ -n "${API1_DNS}" ]]; then export API1_BASE_URL="http://${API1_DNS}"; fi
    if [[ -n "${API2_DNS}" ]]; then export API2_BASE_URL="http://${API2_DNS}"; fi
    if [[ -n "${API3_DNS}" ]]; then export API3_BASE_URL="http://${API3_DNS}"; fi
    if [[ -n "${API4_DNS}" ]]; then export API4_BASE_URL="http://${API4_DNS}"; fi
    if [[ -n "${WEB_DNS}" ]]; then export WEB_BASE_URL="http://${WEB_DNS}"; fi
fi

API1_BASE_URL="${API1_BASE_URL:-http://localhost:8080}"
API2_BASE_URL="${API2_BASE_URL:-http://localhost:8080}"
API3_BASE_URL="${API3_BASE_URL:-http://localhost:8081}"
API4_BASE_URL="${API4_BASE_URL:-http://localhost:8080}"
WEB_BASE_URL="${WEB_BASE_URL:-http://localhost:8080}"

if [[ "${TEST_MODE}" == "stats" ]]; then
    TEST_SCRIPT="${SCRIPT_DIR}/stats-load-test.js"
    PEAK_TARGET="41,219 RPS (Thin Vertical Slice /stats)"
else
    TEST_SCRIPT="${SCRIPT_DIR}/full-envelope-load-test.js"
    PEAK_TARGET="46,313 RPS (Full Envelope: /stats, /auth, /payments, web)"
fi

echo "[INFO] Configuration:"
echo "       - Test Mode:       ${TEST_MODE}"
echo "       - Test Script:     ${TEST_SCRIPT}"
echo "       - Peak Target:     ${PEAK_TARGET}"
echo "       - API #1 Target:   ${API1_BASE_URL}"
echo "       - API #2 Target:   ${API2_BASE_URL}"
echo "       - API #3 Target:   ${API3_BASE_URL}"
echo "       - API #4 Target:   ${API4_BASE_URL}"
echo "       - Web Target:      ${WEB_BASE_URL}"
echo "--------------------------------------------------------------------------------"

# Health Check verification
echo "[INFO] Probing targets health..."
curl -sf "${API1_BASE_URL}/healthz" > /dev/null && echo "  [OK] API #1 endpoint reachable" || echo "  [WARN] API #1 endpoint unreachable (will test anyway if mock)"
curl -sf "${API3_BASE_URL}/healthz" > /dev/null && echo "  [OK] API #3 endpoint reachable" || echo "  [WARN] API #3 endpoint unreachable (will test anyway if mock)"

echo "--------------------------------------------------------------------------------"
echo "[INFO] Starting k6 execution (${TEST_MODE})..."

K6_ENV_ARGS=(
    -e API1_BASE_URL="${API1_BASE_URL}"
    -e API2_BASE_URL="${API2_BASE_URL}"
    -e API3_BASE_URL="${API3_BASE_URL}"
    -e API4_BASE_URL="${API4_BASE_URL}"
    -e WEB_BASE_URL="${WEB_BASE_URL}"
)

if command -v k6 &> /dev/null; then
    k6 run "${K6_ENV_ARGS[@]}" "${TEST_SCRIPT}"
else
    docker run --rm -i --network=host \
        "${K6_ENV_ARGS[@]}" \
        -v "${SCRIPT_DIR}:/scripts" \
        grafana/k6 run "/scripts/$(basename "${TEST_SCRIPT}")"
fi

echo "================================================================================"
echo "[SUCCESS] Load test run completed. Review Grafana Dashboard & CloudWatch metrics."
echo "================================================================================"
