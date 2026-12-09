Act as a Principal Cloud Architect and Senior DevOps Engineer. Continue building the IaC repository (Terraform / OpenTofu), implementing EXCLUSIVELY **Milestone 3 (M3)**.

### Context (Single Source of Truth)
Read ONLY the following files (plus the previously generated `outputs.tf` from layers `00`, `01`, `02`, and `observability`):
- `docs/lld/module-contracts.md`
- `docs/hld/architecture.md`
- `docs/adr/ADR-003.md` (ECS on AWS Fargate ARM64 and per-path isolation)
- `docs/adr/ADR-005.md` (Write-Behind Pattern: Valkey + SQS + Batch Upsert for `/stats`)
- `docs/adr/ADR-010.md` (OpenTelemetry ADOT)
- `docs/capacity-planning/01-architectural-assumptions.md`
- `docs/capacity-planning/03-compute-ecs-domain-isolation.md`
- `docs/capacity-planning/05-critical-business-paths.md`

### Milestone 3 (M3) Scope: Thin Vertical Slice (`/stats` at 41.2k RPS)
1. Implement the reusable `compute-ecs-fargate` module (ECS clusters on **AWS Fargate ARM64 / Graviton**, ALB, autoscaling, **OpenTelemetry ADOT** sidecar), parameterizing services via a map (`for_each`) to launch **exclusively the vertical slice for the `/stats` path** at this stage (specifically for **API #1 and API #3 clusters**, which generate >95% of traffic) along with the *Batch Upsert* worker (SQS -> Aurora every 2 s).
2. Prepare:
   - Load test definitions (e.g., k6) and a minimal reference container (echo/benchmark with OTel SDK, Valkey/SQS client, and *Load Shedding* support) in `scripts/load-test/`.
   - A permanent operational runbook in **`docs/runbooks/load-testing-46k-rps.md`** with detailed instructions for simulating the peak of **38.5–41.2k RPS on `/stats`** (and ultimately **46,313 Peak RPS**) in the `perf-opt` environment, along with sizing verification criteria.
   - Update to the `terraform apply` sequence in `README.md`.

### Execution Rules
- vCPU/RAM sizes, autoscaling limits, and *Write-Behind* configuration must stem from the documentation.
- Run local validation (`fmt`, `validate`, `tflint` / `checkov`).
- Summarize created files and instructions for running the `/stats` load test post-`terraform apply`, and STOP.
