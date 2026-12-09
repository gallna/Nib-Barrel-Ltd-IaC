## Section 11: CI/CD, Infrastructure as Code, and Team Organization

### 11.1. Infrastructure as Code Architecture (OpenTofu / Terraform)

With 44 engineers working in parallel across 4 APIs, a Web app, and two AWS regions, keeping the entire infrastructure in a single Terraform state file (`terraform.tfstate`) would cause constant locks (`State Lock`) and the risk of accidentally overwriting the production database when updating a WAF rule.

We employ a **Layered State Architecture**:

#### Repository Breakdown (`infra-gaming-aws/`):

1. **`00-foundation/` (Infrequent changes — quarterly):** AWS Organizations, SCPs (non-EU region lockdown), accounts, IAM Identity Center, Multi-Region KMS keys, and IPAM.
2. **`01-network-edge/` (Monthly changes):** VPCs (`core_gaming`, `standard_gaming`), subnets, NAT Gateways, VPC Endpoints, Global Accelerator, Route 53 ARC, CloudFront, and WAF rules.
3. **`02-data-stateful/` (Cautious changes — high protection):** Aurora Global Database clusters, RDS Proxy, ElastiCache (Valkey), DynamoDB Global Tables, and SQS queues. Maintains a separate state per API (`api-1`..`api-4`) so that updating *Theognis per Megara*'s database does not block work on *Pythodorus 3*.
4. **`03-compute-apps/` (Daily changes — CI/CD):** ECS clusters, Fargate services (`/stats`, `/auth`, `/payments`, `web`), ALB rules, autoscaling policies, and SLO alarm definitions.

**IaC Hygiene Rules:**

* **Keyless Authentication (OIDC):** GitHub Actions / GitLab CI pipelines connect to AWS exclusively via **OpenID Connect (OIDC)** — zero long-lived `AWS_ACCESS_KEY_ID` credentials.
* **Automated Security Gates (*Policy-as-Code*):** Every Pull Request in the IaC repository must automatically pass: `tofu fmt -check`, `tofu validate`, `tflint`, and **Checkov / Trivy** security scanning (blocking resource deployments missing KMS encryption or featuring open Security Groups).
* **Drift Detection:** A nightly CI job runs `tofu plan -detailed-exitcode` across all production layers and alerts SREs on Slack if anyone made manual modifications in the AWS Console.

---

### 11.2. Application CI/CD Pipelines and Canary Deployments (Zero-Downtime)

Deploying new code must never breach our **SLI ≥ 99.5%**. We apply full automation to building and progressive releasing:

1. **Build and Hardening (CI):**
* Multi-architecture container image builds (**ARM64 / Graviton**) based on minimal base images (`distroless` or `alpine` without bash/curl shells in production).
* CVE vulnerability scanning in **Amazon ECR (Inspector)** and cryptographic image signing using **AWS Signer / Cosign** (ECS rejects unsigned images).


2. **Progressive Deployment Strategy (ECS Canary):**
* Deployments to `Staging` and `Prod` are executed via **AWS CodeDeploy for Amazon ECS** under **`CodeDeployDefault.ECSCanary10Percent5Minutes`**:
* **Step 1:** The new task version starts handling **10% of production traffic** for **5 minutes**.
* **Step 2 (Automated SRE Gate):** CodeDeploy in real-time monitors CloudWatch alarms tied to our SLOs (`HTTP 5xx` error rate, ALB `p99` latency, SQS/RDS write errors). If any metric exceeds the threshold, CodeDeploy **automatically rolls back traffic** to the old version and terminates faulty containers within **15 seconds** without human intervention.
* **Step 3:** If the 5-minute canary window passes cleanly, traffic is smoothly shifted to **100%** of the new version.




3. **Safe Database Schema Migrations (*Expand and Contract*):**
* Prohibition of direct destructive SQL changes (e.g., `DROP COLUMN`, `RENAME TABLE`, creating indexes without `CONCURRENTLY` in PostgreSQL).
* Migrations (managed via **Flyway / Liquibase**) are executed as a separate step prior to container deployment strictly in a backward-compatible model (*Expand* -> deploy new code -> *Contract* in a subsequent release).



---

### 11.3. Team Organization (22 Senior DevOps + 22 Senior SRE)

Having 44 senior engineers is immense manpower, but without a clear separation of ownership boundaries, it rapidly leads to chaos and duplicated effort. We organize them into **6 specialized squads (7–8 people each)** following proven *Team Topologies* patterns:

| Squad | Composition | Responsibility and Domain |
| --- | --- | --- |
| **1. Core Platform & Edge Team** | 6 DevOps + 2 SRE | AWS Organizations accounts, VPC networking, Global Accelerator, CloudFront, WAF, IPAM, shared base Terraform modules. |
| **2. Data & Storage Reliability Team** | 4 DevOps + 4 SRE | Aurora Global Database clusters (PG and MySQL), RDS Proxy, Valkey, DynamoDB, data partitioning, RPO/RTO tests, and backups. |
| **3. CI/CD & Developer Experience Team** | 6 DevOps + 1 SRE | Build pipelines, ECR registry, Ephemeral PR environments, 1:1 Perf/Opt environment, synthetic data generators. |
| **4. Observability & Chaos Engineering Team** | 2 DevOps + 5 SRE | OpenTelemetry stack, Managed Prometheus/Grafana, SLO Burn Rate alert configuration, Chaos Engineering (AWS FIS) tests, and *GameDays* organization. |
| **5. Stream-Aligned Squad: Core Hits (API #1 & #3)** | 2 DevOps + 5 SRE | Direct support for *Pythodorus 3* (75M MAU) and *Agrippa Mosa 1/2* (52M MAU) — 95% of ecosystem traffic; `/stats` tuning and Canary deployments. |
| **6. Stream-Aligned Squad: Growth & Web (API #2, #4 & Web)** | 2 DevOps + 5 SRE | Direct support for *Theognis per Megara*, *Dienekes Plaza* (Android + Web), and the BFF/SSR layer. |

#### On-Call Rotation Model:

* With 22 Senior SREs, we maintain **two independent 24/7 rotations** (*Primary On-Call* + *Secondary Escalation* for CET/EET time zone):
* **Rotation A (Infrastructure & Data SRE):** responsible for networking, Aurora databases, Valkey, and Multi-Region DR procedures.
* **Rotation B (Application & Edge SRE):** responsible for ECS services, Canary deployments, 3rd-party integrations, and WAF.


* Each engineer is on call once every **5–6 weeks**, completely eliminating burnout and leaving ample time for project automation work.

---

### 11.4. Batch Parameters for Terraform / Gemini CLI (Section 11)

```hcl
locals {
  iac_state_layers = [
    "00-foundation",
    "01-network-edge",
    "02-data-stateful-api1",
    "02-data-stateful-api2",
    "02-data-stateful-api3",
    "02-data-stateful-api4",
    "03-compute-apps"
  ]

  codedeploy_ecs_config = {
    deployment_config_name = "CodeDeployDefault.ECSCanary10Percent5Minutes"
    auto_rollback_enabled  = true
    auto_rollback_events   = ["DEPLOYMENT_FAILURE", "DEPLOYMENT_STOP_ON_ALARM"]
    termination_wait_time  = 5 # minutes for potential instant rollback without container restart
  }
}
```
