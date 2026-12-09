Act as a Principal Cloud Architect and Senior DevOps Engineer. Generate production-grade IaC code (Terraform / OpenTofu) for our AWS gaming infrastructure, implementing EXCLUSIVELY **Milestone 1 (M1)**.

### Context (Single Source of Truth)
Read ONLY the following repository files:
- `README.md`
- `docs/lld/module-contracts.md`
- `docs/governance/cidr-plan.md`
- `docs/governance/tagging-policy.md`
- `docs/hld/architecture.md`
- `docs/adr/ADR-001.md` (Multi-Region Warm Standby)
- `docs/adr/ADR-002.md` (Global Accelerator and Route 53 ARC)
- `docs/adr/ADR-008.md` (AWS Organizations Account Isolation and Perf/Opt)
- `docs/adr/ADR-009.md` (Crypto-Shredding / KMS for GDPR)
- `docs/adr/ADR-010.md` (OpenTelemetry ADOT, AMP, and AMG)
- `docs/capacity-planning/01-architectural-assumptions.md`
- `docs/capacity-planning/02-regional-topology-network.md`
- `docs/capacity-planning/08-security-gdpr-bi-liveops.md`
- `docs/capacity-planning/09-observability-sre-incidents.md`
- `docs/capacity-planning/11-cicd-iac-team-org.md`

### Milestone 1 (M1) Scope: Foundations, Network/Edge, AWS Limits, and Observability Skeleton
1. Create directory structure (`modules/`, `environments/`, `scripts/`) and a `Makefile` (`fmt`, `validate`, `tflint`, `checkov`) compliant with the **4 isolated state layers** from `module-contracts.md` and Section 11.
2. Implement `00-foundation`: AWS Organizations account structure (`shared-services`, `dev`, `staging`, `perf-opt`, `prod`), SCPs restricting regions to the EU, IAM/OIDC for CI/CD, Multi-Region AWS KMS keys (including Crypto-Shredding per ADR-009), and **AWS Service Quotas** resources from Section 2 to support **46,313 Peak RPS** (273 Fargate containers, ENIs, etc.) for `eu-central-1` and `eu-west-1` (add the `enable_service_quotas = true` variable to allow easy toggling on `aws-emulator`).
3. Implement `01-network-edge`: `network-vpc` module (3 AZs in `eu-central-1` and `eu-west-1` per `cidr-plan.md`) and `edge-routing` module (**AWS Global Accelerator** for 4 API clusters with <30s failover, **Route 53 ARC**, and **Amazon CloudFront + WAF** for *Dienekes Plaza Web*).
4. Implement the `observability-security` **skeleton**: Amazon Managed Prometheus (AMP) workspaces, Amazon Managed Grafana (AMG) workspaces, and basic alerting channels so every subsequent layer is instrumented from the first `terraform apply`.
5. Wire up these layers in the `perf-opt` environment (1:1 scale) and update the deployment section in `README.md` with the `terraform apply` sequence for M1 layers.

### Execution Rules
- Do not guess parameters, IP addressing, or limits — use exclusively the data from the documentation.
- Run local validation (`fmt`, `validate`, `tflint` / `checkov`).
- Summarize created files, indicate the `terraform apply` sequence (including the flag for `aws-emulator`), and STOP.
