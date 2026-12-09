# Low-Level Design (LLD): Terraform / OpenTofu Module Contracts

## 1. State Layer Architecture and Data Flow
The repository divides infrastructure into **4 independent state layers (*State Layers*)**. Higher layers read data from lower layers exclusively via the `data "terraform_remote_state"` block (S3 Backend with DynamoDB locking), eliminating circular dependencies.

```text
[ 00-foundation ] ---> [ 01-network-edge ] ---> [ 02-data-stateful ] ---> [ 03-compute-apps ]
  (KMS, IAM, Org)       (VPC, AGA, WAF)         (Aurora, Valkey, SQS)     (ECS, ALB, Alarms)

```

---

## 2. Module Interface Specification (`modules/`)

### 2.1. `modules/network-vpc`

Creates an isolated `/16` VPC across 3 availability zones along with NAT Gateways and AWS PrivateLink endpoints.

* **Inputs (`variables.tf`):**
* `environment` (`string`) — environment name (`prod`, `perf-opt`, etc.)
* `vpc_name` (`string`) — e.g. `core-gaming`
* `vpc_cidr` (`string`) — e.g. `10.10.0.0/16`
* `azs` (`list(string)`) — list of 3 availability zones
* `nat_eip_count_per_az` (`number`, default: `2`) — number of EIPs per NAT Gateway (SNAT protection)
* `interface_endpoints` (`list(string)`) — list of AWS PrivateLink services


* **Outputs (`outputs.tf`):**
* `vpc_id` (`string`)
* `public_subnet_ids` (`list(string)`)
* `private_app_subnet_ids` (`list(string)`)
* `isolated_data_subnet_ids` (`list(string)`)
* `vpc_endpoints_sg_id` (`string`)



---

### 2.2. `modules/edge-routing`

Configures AWS Global Accelerator, Route 53 ARC, CloudFront (for Web), and AWS WAF.

* **Inputs (`variables.tf`):**
* `environment` (`string`)
* `primary_alb_arns` (`map(string)`) — map of `api_1..api_4, web` -> ALB ARN in `eu-central-1`
* `dr_alb_arns` (`map(string)`) — map of `api_1..api_4, web` -> ALB ARN in `eu-west-1`
* `waf_rate_limit_5min` (`number`, default: `3000`)
* `web_static_bucket_domain` (`string`)


* **Outputs (`outputs.tf`):**
* `global_accelerator_ips` (`map(list(string))`) — static Anycast IP addresses per API
* `arc_routing_control_arns` (`map(string)`) — ARNs of DR failover routing controls
* `cloudfront_distribution_domain` (`string`)
* `waf_web_acl_arn` (`string`)



---

### 2.3. `modules/data-aurora-global`

Creates an Amazon Aurora Global Database cluster (PostgreSQL 16 or MySQL 8.0), Graviton instances, I/O-Optimized mode, and Amazon RDS Proxy.

* **Inputs (`variables.tf`):**
* `api_key` (`string`) — `api_1`..`api_4`
* `engine` (`string`) — `aurora-postgresql` or `aurora-mysql`
* `engine_version` (`string`)
* `primary_instance_class` (`string`) — e.g. `db.r8g.16xlarge`
* `reader_instance_class` (`string`)
* `reader_count` (`number`)
* `dr_instance_class` (`string`)
* `primary_subnet_ids` (`list(string)`) — `isolated_data_subnet_ids` from `eu-central-1`
* `dr_subnet_ids` (`list(string)`) — `isolated_data_subnet_ids` from `eu-west-1`
* `kms_key_arn` (`string`) — Multi-Region KMS key


* **Outputs (`outputs.tf`):**
* `global_cluster_id` (`string`)
* `primary_rds_proxy_rw_endpoint` (`string`)
* `primary_rds_proxy_ro_endpoint` (`string`)
* `dr_rds_proxy_rw_endpoint` (`string`)
* `dr_rds_proxy_ro_endpoint` (`string`)
* `db_secret_arn` (`string`)
* `db_security_group_id` (`string`)



---

### 2.4. `modules/data-valkey-dynamodb`

Creates an ElastiCache cluster (Valkey Cluster Mode Enabled), DynamoDB Global Tables for `/auth`, and SQS queues (+ DLQ) for `/stats` and payment reconciliation.

* **Inputs (`variables.tf`):**
* `api_key` (`string`)
* `valkey_node_type` (`string`)
* `valkey_shards` (`number`)
* `valkey_replicas_per_shard` (`number`)
* `subnet_ids` (`list(string)`) — `isolated_data_subnet_ids`
* `kms_key_arn` (`string`)
* `create_auth_global_table` (`bool`, default: `false`) — created once for shared auth tier


* **Outputs (`outputs.tf`):**
* `valkey_configuration_endpoint` (`string`)
* `valkey_security_group_id` (`string`)
* `stats_sqs_queue_url` (`string`)
* `stats_sqs_queue_arn` (`string`)
* `payments_reconciliation_queue_url` (`string`)
* `dynamodb_auth_table_name` (`string`)



---

### 2.5. `modules/compute-ecs-fargate`

Creates an ECS cluster, ALB with path-based routing (`/v1/stats/*`, `/v1/auth/*`, `/v1/payments/*`), isolated Fargate ARM64 services, autoscaling policies, and CodeDeploy Canary deployment groups.

* **Inputs (`variables.tf`):**
* `cluster_name` (`string`)
* `vpc_id` (`string`)
* `public_subnet_ids` (`list(string)`) — for ALB
* `private_subnet_ids` (`list(string)`) — for Fargate tasks
* `services_config` (`map(object({ cpu = number, memory = number, min = number, max = number, rps_target = number, path = string }))`)
* `container_image_uri` (`string`)
* `environment_variables` (`map(string)`) — RDS Proxy, Valkey, SQS endpoints
* `waf_web_acl_arn` (`string`)
* `enable_canary_deployment` (`bool`)


* **Outputs (`outputs.tf`):**
* `ecs_cluster_arn` (`string`)
* `alb_arn` (`string`)
* `alb_dns_name` (`string`)
* `ecs_tasks_security_group_id` (`string`)
* `service_arns` (`map(string)`)



---

### 2.6. `modules/observability-security`

Configures Multi-Region KMS keys, Multi-Window SLO Burn Rate alarms, CloudWatch Synthetics canaries, and Chaos Engineering experiments (AWS FIS).

* **Inputs (`variables.tf`):**
* `environment` (`string`)
* `alb_arn_suffixes` (`map(string)`)
* `slo_targets` (`object({ payments = number, auth = number, stats = number })`)
* `pagerduty_sns_topic_arn` (`string`)
* `enable_chaos_experiments` (`bool`)


* **Outputs (`outputs.tf`):**
* `kms_multi_region_key_arn` (`string`)
* `slo_alarm_arns` (`map(string)`)
* `synthetics_canary_names` (`list(string)`)
