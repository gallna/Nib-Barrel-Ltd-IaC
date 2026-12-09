Act as a Principal Cloud Architect and Senior DevOps Engineer. Finalize the IaC repository (Terraform / OpenTofu), implementing **Milestone 5 (M5)**.

### Context (Single Source of Truth)
Read the following files and the `variables.tf` / `outputs.tf` files of all modules in `modules/`:
- `docs/requirements/nfr-baseline.md`
- `docs/lld/module-contracts.md`
- `docs/governance/tagging-policy.md`
- `docs/adr/ADR-001.md` (Multi-Region Warm Standby)
- `docs/adr/ADR-008.md` (AWS Account Isolation and 1:1 Perf/Opt)
- `docs/adr/ADR-010.md` (Observability ADOT, AMP, AMG)
- `docs/adr/ADR-011.md` (Canary Deployments)
- `docs/capacity-planning/01-architectural-assumptions.md`
- `docs/capacity-planning/07-resilience-ha-dr.md`
- `docs/capacity-planning/09-observability-sre-incidents.md`
- `docs/capacity-planning/10-environments-test-data.md`
- `docs/capacity-planning/12-tradeoffs-risks-evolution.md`

### Milestone 5 (M5) Scope: Full Observability, Chaos Engineering (FS), and Environments (`environments/`)
1. Complete the `observability-security` module with:
   - **AWS X-Ray** with *Tail-Based Sampling* rules (100% of errors and slow requests, 0.5% of normal traffic — Section 9).
   - Alerting based exclusively on **SLO Burn Rate** (for overall SLI ≥ 99.5% and critical `/payments` SLO 99.99%) and synthetic tests.
   - **AWS Fault Injection Service (FIS)** experiment scenarios verifying resilience under full **46,313 Peak RPS** traffic (AZ outage, Valkey cache loss + *Progressive Ramp-Up*, 3rd-party degradation, region failover).
2. Configure all target environments in `environments/`: `shared-services`, `dev` (ephemeral for PRs), `staging` (15% scale, 100% architectural parity), `perf-opt` (1:1 scale), and `prod`, tying together the **4 isolated state layers** per environment and applying exact scale multipliers from Section 10.
3. Create a complete list of FIS scenarios and a *Production Readiness Review* gate in **`docs/runbooks/chaos-fis-and-go-live-checklist.md`** prior to production traffic opening, and finalize the complete `terraform apply` guide in `README.md`.

### Execution Rules
- Do not guess multipliers or environment parameters — use exclusively the values from the documentation.
- Run full validation across the entire repository (`make fmt`, `make validate`, security scanning).
- Summarize the complete repository state and indicate any areas requiring manual supply of external secrets/IDs.
