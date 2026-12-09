# Cloud Governance: Resource Tagging Policy

## 1. Objective and Enforcement
Every resource created in AWS must have a complete set of tags enabling team accountability (44 engineers across 6 squads), Grafana dashboard filtering, and the enforcement of security and GDPR policies.

* **CI/CD Enforcement:** The **Checkov** tool blocks Terraform Pull Requests missing required tags.
* **AWS Enforcement:** **AWS Organizations Tag Policies** block resource creation without correct tag values at the account level.
* **Terraform Propagation:** All global tags are defined in the `default_tags` block of the `provider "aws"` block.

---

## 2. Mandatory Tag Keys

| Tag Key | Format / Allowed Values | Description and Purpose | Example |
| :--- | :--- | :--- | :--- |
| **`Environment`** | `shared` \| `audit` \| `dev` \| `staging` \| `perf-opt` \| `load-gen` \| `prod` | Specifies lifecycle and isolation level of the resource. | `prod` |
| **`ServiceDomain`** | `api-1` \| `api-2` \| `api-3` \| `api-4` \| `web-dienekes` \| `platform` \| `analytics` | Assigns the resource to a specific API, game, or shared tier. | `api-1` |
| **`ServicePath`** | `stats` \| `auth` \| `payments` \| `frontend` \| `shared` | Identifies business path criticality (linked to SLO). | `payments` |
| **`OwnerSquad`** | `core-platform` \| `data-reliability` \| `cicd-devex` \| `observability-sre` \| `squad-core-hits` \| `squad-growth-web` | Points to one of the 6 engineering squads responsible for incidents. | `squad-core-hits` |
| **`DataClassification`** | `public` \| `internal` \| `confidential` \| `pii-gdpr` | Specifies KMS encryption requirements and GDPR deletion procedure. | `pii-gdpr` |
| **`BackupTier`** | `critical-dr` \| `standard` \| `ephemeral-none` | Controls AWS Backup policies, PITR, and `perf-opt` parking scripts. | `critical-dr` |
| **`ManagedBy`** | `opentofu` \| `terraform` | Guarantees the resource is managed exclusively via IaC code. | `opentofu` |
| **`StateLayer`** | `00-foundation` \| `01-network-edge` \| `02-data-stateful` \| `03-compute-apps` | Facilitates rapid location of the Terraform state file during an incident. | `02-data-stateful` |
| **`ComplianceScope`** *(optional)* | `iso27001` \| `gdpr` \| `none` | Facilitates automated filtering and reporting in AWS Config Conformance Packs. | `iso27001` |

---

## 3. Resource Naming Convention
All AWS resources follow a uniform naming pattern:
`{project}-{env}-{region_short}-{domain}-{resource_type}-{suffix}`

* `project`: `gm` (Gaming Platform)
* `region_short`: `euc1` (`eu-central-1`), `euw1` (`eu-west-1`)
* **Examples:**
  * ECS Cluster: `gm-prod-euc1-api1-ecs`
  * Aurora Database: `gm-prod-euc1-api1-aurora-pg`
  * SQS Queue: `gm-prod-euc1-api1-stats-queue`
