Act as a Principal Cloud Architect and Senior DevOps Engineer. Continue building the IaC repository (Terraform / OpenTofu), implementing EXCLUSIVELY **Milestone 4 (M4)**.

### Context (Single Source of Truth)
Read ONLY the following files (plus the existing `compute-ecs-fargate` module from M3 and `outputs.tf` of layers `00`–`02`):
- `docs/lld/module-contracts.md`
- `docs/hld/architecture.md`
- `docs/adr/ADR-003.md` (ECS Fargate ARM64 and per-path isolation — 13 services across 5 clusters)
- `docs/adr/ADR-006.md` (Stateless ES256 JWT and DynamoDB Global Tables for `/auth`)
- `docs/adr/ADR-007.md` (Strict ACID, Idempotency, and Transactional Outbox for `/payments`)
- `docs/adr/ADR-011.md` (CodeDeploy Canary deployments and Expand-and-Contract migrations)
- `docs/capacity-planning/03-compute-ecs-domain-isolation.md`
- `docs/capacity-planning/05-critical-business-paths.md`
- `docs/capacity-planning/06-external-integrations-resilience.md`
- `docs/capacity-planning/08-security-gdpr-bi-liveops.md`

### Milestone 4 (M4) Scope: Full Compute Layer and Canary Deployments
1. Expand the `compute-ecs-fargate` configuration to include the complete set of **13 isolated services across 5 clusters** (4 API clusters split into `/stats` [41.2k RPS], `/auth` [4.3k RPS], `/payments` [741 RPS, SLO 99.99%] + 1 cluster for *Dienekes Plaza Web*) along with the *Transactional Outbox* worker and 3rd-party reconciliation queueing.
2. Configure **AWS AppConfig** for the LiveOps layer (remote game balance control and *Load Shedding* without container restarts, Sections 7 and 8) and KMS integrations (ES256 / Crypto-Shredding keys).
3. Configure ALB routing rules, dedicated autoscaling policies (up to 273 peak Fargate tasks), and **Canary deployments (10% -> 50% -> 100%) via AWS CodeDeploy** with automatic rollback upon SLI error budget violation (ADR-011).
4. Update `docs/runbooks/load-testing-46k-rps.md` with full **46,313 Peak RPS** traffic scenarios (all paths simultaneously) and update the `terraform apply` sequence in `README.md`.

### Execution Rules
- Maintain full compatibility with the `/stats` service verified in M3.
- Run local validation (`fmt`, `validate`, `tflint` / `checkov`).
- Summarize created files and STOP prior to `terraform apply`.
