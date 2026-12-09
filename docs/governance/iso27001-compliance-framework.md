# Cloud Governance: Continuous ISO/IEC 27001:2022 Compliance Framework

* **Status:** Active
* **Owner:** Core Platform Squad, Security & Compliance Officer, Lead SRE
* **Related Decisions:** ADR-008 (Account Isolation), ADR-009 (Crypto-Shredding), ADR-012 (Automated ISO 27001 Monitoring)

---

## 1. Objective and Continuous Compliance Philosophy

The objective of this standard is to ensure full compliance of the gaming ecosystem with the **ISO/IEC 27001:2022** standard while maintaining engineering agility (*Developer Experience* — DX):

1. **Code-First Compliance:** Compliance is implemented directly in Terraform code and cloud policies rather than static paperwork.
2. **Automated Evidence Collection:** All audit evidence is collected automatically by **AWS Config** and **AWS Security Hub**, eliminating manual screenshot preparation.
3. **Immutability and Integrity of Evidence (WORM):** Audit logs are cryptographically protected against modification or deletion via a dedicated `log-archive` account and **S3 Object Lock**.
4. **SCP Guardrails over Tooling Restrictions:** Protection of critical security foundations (logs, regions, encryption) at the AWS Organizations level while leaving engineers full freedom to create and test services in `dev` and `perf-opt` accounts.

---

## 2. Security Account Topology in AWS Organizations

Per ADR-008 and ADR-012, the AWS organization includes dedicated accounts with *Separation of Duties*:

```text
                               AWS Organizations (Root)
                                          │
       ┌──────────────────┬───────────────┴───────────────┬──────────────────┐
       │                  │                               │                  │
 ┌─────▼─────┐     ┌──────▼──────┐                 ┌──────▼──────┐    ┌──────▼──────┐
 │ Core OU   │     │ Security OU │                 │ Workloads OU│    │ Non-Prod OU │
 └─────┬─────┘     └──────┬──────┘                 └──────┬──────┘    └──────┬──────┘
       │                  │                               │                  │
 ┌─────▼──────────┐ ┌─────▼──────────┐ ┌─────────────┐ ┌──▼───────┐   ┌──────▼──────┐
 │shared-services │ │log-archive     │ │security-    │ │prod      │   │dev          │
 │(ECR, CI/CD)    │ │(WORM S3, Trail)│ │tooling (Sec │ │(Frankfurt│   │staging      │
 └────────────────┘ └────────────────┘ │Hub, Config) │ │+ Ireland)│   │perf-opt     │
                                       └─────────────┘ └──────────┘   └─────────────┘
```

### Security Account Roles:
1. **`log-archive` Account:**
   - Dedicated vault for audit logs (AWS CloudTrail, VPC Flow Logs, S3/ALB access logs).
   - No interactive access for engineers (access exclusively via strictly audited Break-Glass roles with multi-person MFA authorization).
   - S3 bucket with **S3 Object Lock in Compliance mode** (365-day retention) and **MFA Delete**.
2. **`security-tooling` Account:**
   - Central account for the Security Operations / SRE team.
   - Configured **AWS Security Hub** aggregator collecting findings from all other accounts.
   - Deployed **AWS Config Conformance Pack: ISO/IEC 27001:2022** rule set.

---

## 3. Hard Guardrails in Service Control Policies (SCPs)

SCP policies are enforced at the Root or OU level and take precedence over any IAM permissions inside accounts:

1. **Ban on Disabling Logging (CloudTrail & Config):**
   - Blocked actions: `cloudtrail:StopLogging`, `cloudtrail:DeleteTrail`, `config:DeleteConfigRule`, `config:StopConfigurationRecorder`.
2. **Enforcement of S3 Block Public Access:**
   - Blocked creation of public S3 buckets and disabling of account-level public access flags (`s3:PutAccountPublicAccessBlock`).
3. **Region Restriction (GDPR / Sovereignty):**
   - Blocked resource creation outside EEA regions (`eu-central-1`, `eu-west-1`), excluding global services (IAM, Route 53, CloudFront, Global Accelerator).
4. **Ban on Leaving the Organization:**
   - Blocked `organizations:LeaveOrganization` on all member accounts.

---

## 4. Engineering Access and Identity (Developer Experience)

To eliminate vulnerabilities related to long-lived access key leaks (`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY`):
* All interactions with the AWS console and CLI occur via **AWS IAM Identity Center**.
* Engineers log in using:
  ```bash
  aws sso login --profile gm-perf-opt
  ```
* CLI credentials are short-lived STS tokens valid for 1 to 8 hours.
* Development machines and CI/CD servers have a strict prohibition against storing static IAM keys in `~/.aws/credentials`.

---

## 5. ISO/IEC 27001:2022 Control Mapping Matrix (Statement of Applicability — SoA)

The table below declares how Annex A requirements of the ISO/IEC 27001:2022 standard are implemented in Nib-Barrel Ltd's infrastructure code:

| ISO 27001:2022 Control | Control Name | Implementation in IaC / AWS Code | Repository Source Files |
| :--- | :--- | :--- | :--- |
| **A.5.15** | Access Control | AWS IAM Identity Center (SSO), Least Privilege roles, no static keys | `modules/foundation/main.tf` |
| **A.5.17** | Authentication Information | Asymmetric KMS ES256 key for JWT signing, no hardcoded passwords (Secrets Manager) | `modules/foundation/main.tf`, `modules/data-aurora-global/main.tf` |
| **A.5.23** | Cloud Services Security | SCPs enforcing EU regions and encryption, AWS Config Conformance Pack | `modules/foundation/main.tf`, `docs/adr/ADR-012.md` |
| **A.8.10** | Information Deletion | Crypto-Shredding pattern (Multi-Region KMS key destruction per player), S3 Lifecycle | `modules/foundation/main.tf`, `docs/adr/ADR-009.md` |
| **A.8.12** | Data Leakage Prevention | AWS WAFv2 (OWASP, Rate Limiting), isolated data subnets, VPC Endpoints | `modules/edge-routing/main.tf`, `modules/network-vpc/main.tf` |
| **A.8.14** | Redundancy of Resources | Multi-Region Warm Standby (Frankfurt -> Ireland), Aurora Global DB, Route 53 ARC | `modules/data-aurora-global/main.tf`, `docs/adr/ADR-001.md`, `ADR-002.md` |
| **A.8.15** | Logging | Central CloudTrail and VPC Flow Logs in `log-archive` account with S3 Object Lock (WORM) | `modules/foundation/main.tf`, `docs/adr/ADR-012.md` |
| **A.8.20** | Network Security | Two /16 VPCs, 9 subnets (3 AZs), no public IPs in App and Data tiers | `modules/network-vpc/main.tf`, `docs/governance/cidr-plan.md` |
| **A.8.24** | Use of Cryptography | KMS CMK encryption at rest (Aurora, Valkey, SQS, S3) and TLS 1.3 in transit | `modules/data-aurora-global/main.tf`, `modules/edge-routing/main.tf` |
| **A.8.28** | Secure Coding & Deployments | Static code analysis Checkov/TFLint in CI/CD, CodeDeploy Canary with auto-rollback | `Makefile`, `modules/compute-ecs-fargate/codedeploy.tf`, `ADR-011.md` |
