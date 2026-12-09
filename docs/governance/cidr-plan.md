# Cloud Governance: Network Addressing Plan (CIDR Plan)

## 1. General Principles
* All address spaces are managed by **Amazon VPC IPAM** within the private RFC 1918 pool (`10.0.0.0/8`).
* **Non-Overlapping CIDRs:** Every AWS account, environment, and region has a unique `/16` block, enabling secure setup of **AWS Transit Gateway** or VPC Peering in the future without routing conflicts.
* **IP Exhaustion Protection:** Every VPC receives a `/16` mask (65,536 IP addresses) to ensure an address buffer for ECS Fargate tasks (`awsvpc`) during sudden autoscaling and Canary deployments.

---

## 2. VPC Block Allocation per Account and Region

| AWS Account (Environment) | VPC Domain | Region | VPC CIDR Block | Availability Zones (AZ) |
| :--- | :--- | :--- | :---: | :--- |
| **`gaming-prod`** | `core-gaming` (API #1, #3) | `eu-central-1` | `10.10.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-prod`** | `standard-gaming` (API #2, #4, Web) | `eu-central-1` | `10.11.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-prod`** | `core-gaming-dr` (API #1, #3) | `eu-west-1` | `10.20.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-prod`** | `standard-gaming-dr` (API #2, #4, Web) | `eu-west-1` | `10.21.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-perf-opt`** | `core-gaming` (1:1 Scale) | `eu-central-1` | `10.30.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-perf-opt`** | `standard-gaming` (1:1 Scale) | `eu-central-1` | `10.31.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-perf-opt`** | `core-gaming-dr` (1:1 Scale) | `eu-west-1` | `10.40.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-perf-opt`** | `standard-gaming-dr` (1:1 Scale) | `eu-west-1` | `10.41.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-staging`** | `staging-primary` (Shared VPC) | `eu-central-1` | `10.50.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-staging`** | `staging-dr` (Shared VPC) | `eu-west-1` | `10.51.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-dev`** | `dev-shared` (Single-Region) | `eu-central-1` | `10.60.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-shared-services`** | `shared-tooling` | `eu-central-1` | `10.70.0.0/16` | `1a`, `1b`, `1c` |
| **`gaming-load-gen`** | `load-generators` | `eu-west-3` (Paris) | `10.80.0.0/16` | `3a`, `3b`, `3c` |
| *Future Expansion* | *Future Expansion* | *EU Regions* | `10.100.0.0/14` | — |

---

## 3. Internal Subnet Division (Template for each `/16` VPC)

Every VPC is identically divided into **9 subnets** (3 tiers × 3 Availability Zones), leaving the upper half of the block (`/17`) as a reserve for future dedicated subnets (e.g., EKS or Redshift):

| Subnet Tier | AZ-1 (offset) | AZ-2 (offset) | AZ-3 (offset) | Mask | Usable IPs / AZ | Purpose |
| :--- | :---: | :---: | :---: | :---: | ---: | :--- |
| **Public Subnets** | `.0.0/22` | `.4.0/22` | `.8.0/22` | `/22` | 1,019 | ALBs, NAT Gateways (1 per AZ) |
| **Isolated Data Subnets** | `.16.0/22` | `.20.0/22` | `.24.0/22` | `/22` | 1,019 | Aurora DB, ElastiCache Valkey, VPC Endpoints |
| **Private App Subnets** | `.32.0/19` | `.64.0/19` | `.96.0/19` | `/19` | 8,187 | ECS Fargate tasks, Amazon RDS Proxy |
| *VPC Reserve* | `.128.0/17` | — | — | `/17` | 32,766 | Expansion reserve |

*(Example for `10.10.0.0/16`: Public = `10.10.0.0/22`, `10.10.4.0/22`, `10.10.8.0/22`; Data = `10.10.16.0/22`, `10.10.20.0/22`, `10.10.24.0/22`; Private App = `10.10.32.0/19`, `10.10.64.0/19`, `10.10.96.0/19`).*
