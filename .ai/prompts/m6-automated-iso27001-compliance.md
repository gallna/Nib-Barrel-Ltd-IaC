Act as a Principal Cloud Architect and Lead Security & Compliance Engineer. Expand the production IaC repository (Terraform / OpenTofu) for our AWS gaming infrastructure, implementing EXCLUSIVELY **Milestone 6 (M6)**.

### Context (Single Source of Truth)
Read ONLY the following repository files:
- `README.md`
- `docs/requirements/nfr-baseline.md` (Section 5: ISO/IEC 27001:2022)
- `docs/adr/ADR-008.md` (AWS Organizations Account Isolation)
- `docs/adr/ADR-009.md` (Crypto-Shredding / GDPR)
- `docs/adr/ADR-012.md` (Automated ISO 27001 Monitoring, Central WORM Log Archive, and AWS Security Hub)
- `docs/governance/iso27001-compliance-framework.md`
- `docs/governance/tagging-policy.md`
- `docs/runbooks/iso27001-audit-evidence-extraction.md`
- `modules/foundation/` (`main.tf`, `variables.tf`, `outputs.tf`)
- `modules/observability-security/` (`main.tf`, `variables.tf`, `outputs.tf`)

### Milestone 6 (M6) Scope: Automated ISO 27001 Compliance Monitoring, WORM Log Archive, and Security Hub
1. **Account Structure Expansion (`modules/foundation`):**
   - Add a dedicated `Security-OU` organizational unit to AWS Organizations along with two accounts: `log-archive` (audit evidence vault) and `security-tooling` (central SOC/SRE operations).
   - Introduce hard guardrails in **Service Control Policies (SCP)**:
     - Absolute ban on disabling audit logging (`cloudtrail:StopLogging`, `cloudtrail:DeleteTrail`, `config:StopConfigurationRecorder`, etc.).
     - Enforcement of `S3 Block Public Access` at the account level and prohibition of public bucket creation.
     - Prohibition of leaving the AWS organization (`organizations:LeaveOrganization`).
2. **Central WORM Log Archive (`modules/foundation` or dedicated module/config):**
   - Create a central S3 bucket for audit logs in the `log-archive` account with **S3 Object Lock in Compliance mode** enabled (365 days retention) and a dedicated KMS CMK policy.
   - Configure organizational **AWS CloudTrail** covering all accounts and regions (`eu-central-1`, `eu-west-1`), dumping compressed and encrypted logs to the WORM bucket.
3. **Continuous Compliance Collection in `modules/observability-security`:**
   - Configure **AWS Config** (recorder configuration for all resources in the region) and deploy the **AWS Config Conformance Pack for ISO/IEC 27001:2022**.
   - Enable **AWS Security Hub** with active standards:
     - `standards/iso-iec-27001-2022`
     - `standards/cis-aws-foundations-benchmark/v/1.4.0`
   - Add a conditional variable `enable_compliance_framework = true` (to allow disabling on the AWS emulator in developer environments).
4. **Verification and Operational Tools:**
   - Verify compliance with runbook [`docs/runbooks/iso27001-audit-evidence-extraction.md`](../../docs/runbooks/iso27001-audit-evidence-extraction.md).
   - Run local validation (`make fmt`, `make validate`, `tflint`, `checkov`).
5. Update Terraform execution commands in the "Milestone 6" section of [`docs/runbooks/milestones-deployment-guide.md`](../../docs/runbooks/milestones-deployment-guide.md) if needed.

### Execution Rules
- Do not harm Developer Experience: engineers in `dev` and `perf-opt` must retain full operational freedom; guardrails protect exclusively audit foundations.
- Summarize created files, indicate the `terraform apply` sequence, and STOP.
