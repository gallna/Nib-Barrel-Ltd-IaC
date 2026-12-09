# Runbook: Milestone 6 (M6) — ISO/IEC 27001:2022 Audit Evidence Extraction (Continuous Compliance)

* **Milestone:** M6 (`.ai/prompts/m6-automated-iso27001-compliance.md`)
* **Owner:** Security & Compliance Officer, Lead SRE, Core Platform Squad
* **Environments:** `security-tooling`, `log-archive`, `prod`, `perf-opt`
* **Operational Target:** Preparation of a complete evidentiary package for ISO 27001 certifying/surveillance audit in **< 1 person-hour**.
* **Base Standard:** **ISO/IEC 27001:2022** standard (specifically controls A.5.15, A.5.23, A.8.10, A.8.14, A.8.15, A.8.20, A.8.24, A.8.28).

---

## 1. Objective and Operational Context

This procedure describes the automated process of collecting and verifying audit evidence confirming compliance with the **ISO/IEC 27001:2022** standard. Instead of manually creating screenshots, we utilize the integrated **AWS Security Hub** engine, **AWS Config Conformance Pack** rules, and cryptographic log protection via **S3 Object Lock (WORM)**.

---

## 2. Prerequisites and Credentials

1. **Audit Role:**
   Log into the central `security-tooling` account using AWS SSO with auditor privileges (e.g., `SecurityAuditor` or `ReadOnlyAccess`):
   ```bash
   aws sso login --profile gm-security-tooling
   export AWS_PROFILE="gm-security-tooling"
   aws sts get-caller-identity
   ```

2. **Required Tools:**
   - AWS CLI v2
   - `jq` (JSON parser)
   - `curl`

---

## 3. Step-by-Step Evidence Extraction Procedure

### Step 1: Generate AWS Security Hub Compliance Report

Retrieve the compliance status of all ISO/IEC 27001:2022 standard controls across the entire AWS organization:

```bash
# 1. Retrieve ISO 27001 standard ARN in Security Hub
ISO_STANDARDS_ARN=$(aws securityhub get-enabled-standards --region eu-central-1 \
  --query "StandardsSubscriptions[?contains(StandardsArn, 'iso-iec-27001')].StandardsArn" --output text)

echo "Active ISO 27001 Standard: ${ISO_STANDARDS_ARN}"

# 2. Retrieve control summary (PASSED vs FAILED)
aws securityhub get-standards-control \
  --standards-subscription-arn "${ISO_STANDARDS_ARN}" \
  --region eu-central-1 \
  --query "StandardsControls[*].{Id:ControlId,Title:Title,Status:ControlStatus,Severity:SeverityRating}" \
  --output json > iso27001_controls_summary.json

# 3. Calculate Compliance Score
TOTAL=$(jq 'length' iso27001_controls_summary.json)
PASSED=$(jq '[.[] | select(.Status=="PASSED")] | length' iso27001_controls_summary.json)
FAILED=$(jq '[.[] | select(.Status=="FAILED")] | length' iso27001_controls_summary.json)
SCORE=$(awk "BEGIN {printf \"%.2f\", (${PASSED}/${TOTAL})*100}")

echo "========================================================"
echo "    ISO/IEC 27001:2022 COMPLIANCE SCORE: ${SCORE}%"
echo "    Passed Controls:    ${PASSED} / ${TOTAL}"
echo "    Non-Compliances:    ${FAILED}"
echo "========================================================"
```

---

### Step 2: Verify Audit Log Immutability (WORM / S3 Object Lock — A.8.15)

Present evidence to the auditor that security event logs cannot be modified or deleted (even by the organization administrator):

```bash
# 1. Switch session to log-archive account
export AWS_PROFILE="gm-log-archive"

LOG_BUCKET=$(aws s3api list-buckets --query "Buckets[?contains(Name, 'log-archive')].Name" --output text)

# 2. Verify Object Lock block in COMPLIANCE mode
aws s3api get-object-lock-configuration \
  --bucket "${LOG_BUCKET}" \
  --query "ObjectLockConfiguration.{Status:ObjectLockEnabled,Rule:Rule.DefaultRetention.{Mode:Mode,Days:Days}}"

# Expected output:
# Mode: "COMPLIANCE" (absolute ban on modification for 365 days)
# Status: "Enabled"

# 3. Empirical evidence protection test (attempting to delete a log file):
TEST_KEY=$(aws s3api list-objects-v2 --bucket "${LOG_BUCKET}" --max-items 1 --query "Contents[0].Key" --output text)
aws s3api delete-object --bucket "${LOG_BUCKET}" --key "${TEST_KEY}" 2>&1 || true

# Expected auditor console result:
# An error occurred (AccessDenied) when calling the DeleteObject operation:
# [WORM Protection] Object is protected by Compliance mode Object Lock.
```

---

### Step 3: Verify AWS CloudTrail Continuity and Integrity (A.8.15)

```bash
# 1. Check Multi-Region Trail status
aws cloudtrail describe-trails \
  --query "trailList[*].{Name:Name,S3Bucket:S3BucketName,IsMultiRegion:IsMultiRegionTrail,LogValidation:LogFileValidationEnabled,KmsKeyId:KmsKeyId}"

# Expected values:
# IsMultiRegionTrail: true
# LogFileValidationEnabled: true (SHA-256 cryptographic checksum with RSA signature)

# 2. Verify absence of gaps in event logging
TRAIL_NAME=$(aws cloudtrail describe-trails --query "trailList[0].Name" --output text)
aws cloudtrail get-trail-status \
  --name "${TRAIL_NAME}" \
  --query "{IsLogging:IsLogging,LatestDeliveryTime:LatestDeliveryTime}"
```

---

### Step 4: Verify Hard Guardrails in SCPs (A.5.15 & A.5.23)

Present Service Control Policies (SCPs) blocking destructive operations at the AWS Organizations level:

```bash
export AWS_PROFILE="gm-shared-services" # or Management/Root account profile

# 1. List SCP policies in the organization
aws organizations list-policies --filter "SERVICE_CONTROL_POLICY" \
  --query "Policies[?Name!='FullAWSAccess'].{Id:Id,Name:Name,Description:Description}"

# 2. Inspect policy blocking log disabling and public S3 access
POLICY_ID=$(aws organizations list-policies --filter "SERVICE_CONTROL_POLICY" \
  --query "Policies[?contains(Name, 'Audit') or contains(Name, 'Security')].Id" --output text | awk '{print $1}')

aws organizations describe-policy --policy-id "${POLICY_ID}" --query "Policy.Content" --output text | jq .
```

---

### Step 5: Verify Absence of Static IAM Credentials (A.5.17)

Generate and inspect the IAM credential report confirming the absence of active static access keys (`access_key_1_active == false`):

```bash
# 1. Request credential report generation
aws iam generate-credential-report

# 2. Retrieve and decode CSV report
aws iam get-credential-report --query "Content" --output text | base64 -d > credential_report.csv

# 3. Verify if any users possess active static access keys
```
