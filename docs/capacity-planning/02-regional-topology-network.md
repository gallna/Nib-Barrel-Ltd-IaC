## Section 2: Regional Topology, Network, and Global Routing (Europe)

### 2.1. AWS Region Selection and Data Sovereignty (GDPR)

To serve 134M MAU from Europe with the lowest network latency and full GDPR compliance (data never leaves the European Economic Area), we select the two largest and most mature AWS regions in Europe:

1. **Primary Region: `eu-central-1` (Frankfurt)**
* Central geographical location in Europe (lowest average RTT for players from Germany, Poland, France, Italy, and Benelux).
* Highest availability of all AWS services (Aurora Global Database, ECS Fargate, Global Accelerator endpoints) and 3 physically isolated Availability Zones (`eu-central-1a`, `1b`, `1c`).


2. **Disaster Recovery (DR) Region: `eu-west-1` (Ireland)**
* Full service parity with Frankfurt, excellent transatlantic and Western European connectivity, very low cross-region replication latency (~20–24 ms RTT between `eu-central-1` and `eu-west-1`).
* Guarantees survival of a complete Frankfurt region outage while maintaining **RTO ≤ 15 min** and **RPO ≤ 5 min**.



---

### 2.2. Edge Layer and Intelligent Global Routing

At **46.3k Peak RPS** originating mainly from mobile devices (Android), relying solely on DNS records is too risky — mobile carriers aggressively ignore low TTL values, which would extend failover (DR) beyond our 15-minute RTO window.

We split incoming traffic into two specialized paths:

#### Path A: Game API Traffic (API #1 – #4) -> AWS Global Accelerator + Route 53 ARC

* **AWS Global Accelerator (AGA):** provides two static **Anycast IP** address pairs (separate accelerators or separate listener groups per API for full *blast radius* isolation). Player traffic enters the AWS backbone network at the nearest edge location (Warsaw, Paris, London, Frankfurt edge locations) and flows over the private AWS network to `eu-central-1`.
* **Lightning-Fast Failover:** In the event of a Frankfurt region failure, **Amazon Route 53 Application Recovery Controller (ARC)** (data-plane-based routing control, resilient to AWS control plane outages) shifts traffic weights in Global Accelerator to `0%` for Frankfurt and `100%` for Ireland. The change propagates globally in **~30 seconds** without any IP address changes on Android clients.
* **DDoS Protection:** Global Accelerator has natively built-in **AWS Shield Standard** protection at layers L3/L4, and on the attached Application Load Balancers (ALBs) we deploy **AWS WAF** + **AWS Shield Advanced**.

#### Path B: Web Application (*Dienekes Plaza Web*) -> Amazon CloudFront + WAF

* **Amazon CloudFront:** serves static assets (JS, CSS, images, WebAssembly) directly from Edge locations across Europe (offloading ECS containers by 90%+) and routes dynamic SSR/BFF traffic to the ALB in the primary region (with automatic *Origin Failover* to the DR region `eu-west-1`).
* **AWS WAF (Web Application Firewall):** attached both to CloudFront and directly to the ALBs serving the 4 APIs. Enforces *Rate-Based Rules* (protecting `/auth` and `/stats` from floods), blocks known botnets, and enforces required mobile app authorization headers.

---

### 2.3. VPC Network Architecture and Addressing Plan (IPAM)

Instead of dumping everything into one giant VPC or creating dozens of small, hard-to-maintain networks, we apply a **domain architecture (2 VPCs per region)** centrally managed by **Amazon VPC IP Address Manager (IPAM)**:

1. **Core-Gaming VPC (`10.10.0.0/16` in `eu-central-1`, `10.20.0.0/16` in `eu-west-1`):** handles high-volume *API #1* and *API #3* (95% of traffic).
2. **Standard-Gaming VPC (`10.11.0.0/16` in `eu-central-1`, `10.21.0.0/16` in `eu-west-1`):** handles *API #2*, *API #4*, and the *Dienekes Plaza Web* service.

**Why `/16` (65,536 IP addresses) per VPC?**
Every **ECS Fargate** task (in `awsvpc` network mode) receives its own dedicated IPv4 address from the private subnet. During a sudden traffic surge or Blue/Green deployment (doubling container count), lack of free IP addresses in the subnet is one of the most common hidden causes of autoscaling failures. A `/16` mask completely eliminates this problem.

#### Subnet Layer Division in each VPC (evenly distributed across 3 AZs):

| Subnet Tier | Mask per AZ (3x) | Usable IPs / AZ | Role and Resources | Internet Access |
| --- | --- | --- | --- | --- |
| **Public Subnets** | `/22` | 1,019 | Application Load Balancers (ALB), NAT Gateways (1 per AZ) | Direct via Internet Gateway (IGW) |
| **Private App Subnets** | `/19` | 8,187 | **ECS Fargate** tasks (4 APIs + Web), Amazon RDS Proxy | Outbound only via local NAT Gateway in the same AZ |
| **Isolated Data Subnets** | `/22` | 1,019 | **Amazon Aurora** clusters, **ElastiCache (Valkey/Redis)**, VPC Endpoints | **No access** (neither inbound nor outbound) |

---

### 2.4. Internal Traffic Optimization and Bottleneck Protection

With an unlimited budget, our main enemy is not transfer cost, but **bandwidth limits and packets per second (PPS)** on network devices:

1. **AWS PrivateLink (Interface VPC Endpoints):** we create private endpoints inside the VPC for all AWS services used by containers (`ECR`, `Secrets Manager`, `CloudWatch Logs`, `SQS`, `Kinesis`, `DynamoDB`, `S3`, `KMS`). As a result, no internal traffic (e.g., pulling Docker images during autoscaling or sending 41k events/sec to SQS/Kinesis) traverses the NAT Gateways.
2. **Dedicated NAT Gateways per AZ (3x per VPC):** used exclusively for outbound communication with external providers (Google Play Billing receipt verification, Web payment gateways, third-party OAuth providers). We assign them elastic IP pools (up to 8 Elastic IPs per NAT Gateway) to avoid source port exhaustion (**SNAT Port Exhaustion**) during sudden spikes of requests to Google APIs.
3. **Cross-Zone Load Balancing and NLB/ALB:** in front of ECS clusters, we deploy dedicated **Application Load Balancers** for each API (4 ALBs + 1 ALB for Web), pre-warmed (*ALB Pre-Warming* requested via AWS Support prior to launch/migration) to accept the jump to 46.3k RPS without delay.

---

### 2.5. Critical AWS Service Quotas to Increase Before Go-Live

Default limits of a fresh AWS account would halt this system in minutes. Within Terraform code (`aws_servicequotas_service_quota`), we raise at startup:

* **Fargate On-Demand vCPU count:** from default 100–500 to **10,000 vCPU** per region.
* **VPC Elastic IP addresses:** from 5 to **50** per region.
* **ALB Target Groups per Load Balancer:** from 100 to **200**.
* **NAT Gateway active connections:** monitoring `ErrorPortAllocation` metric + configuring multiple IP addresses on NAT Gateways.

---

### 2.6. Batch Parameters for Terraform / Gemini CLI (Section 2)

```hcl
locals {
  regions = {
    primary = "eu-central-1" # Frankfurt
    dr      = "eu-west-1"    # Ireland
  }

  vpc_topology = {
    primary = {
      core_gaming     = { cidr = "10.10.0.0/16", azs = ["eu-central-1a", "eu-central-1b", "eu-central-1c"] }
      standard_gaming = { cidr = "10.11.0.0/16", azs = ["eu-central-1a", "eu-central-1b", "eu-central-1c"] }
    }
    dr = {
      core_gaming     = { cidr = "10.20.0.0/16", azs = ["eu-west-1a", "eu-west-1b", "eu-west-1c"] }
      standard_gaming = { cidr = "10.21.0.0/16", azs = ["eu-west-1a", "eu-west-1b", "eu-west-1c"] }
    }
  }

  vpc_endpoints_interface = [
    "ecr.api", "ecr.dkr", "logs", "sqs", "kinesis-firehose", "dynamodb", "secretsmanager", "kms"
  ]
}
```
