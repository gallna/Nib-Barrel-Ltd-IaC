# Non-Functional Requirements (NFR) & Traffic Baseline

## 1. System Scope and Games
The ecosystem includes **4 REST API endpoints** and **1 Web application** deployed in **Amazon ECS** containers on AWS in Europe:

| Game Title | Platform | Assigned API | Database Engine | Declared DAU | MAU |
| :--- | :--- | :--- | :--- | ---: | ---: |
| **Pythodorus 3** | Android | API #1 | PostgreSQL / Aurora PG | 6.0M | 75.0M |
| **Theognis per Megara** | Android | API #2 | PostgreSQL / Aurora PG | 0.2M | 1.0M |
| **Agrippa Mosa** | Android | API #3 (shared) | PostgreSQL / Aurora PG | 4.0M | 50.0M |
| **Agrippa Mosa 2** | Android | API #3 (shared) | PostgreSQL / Aurora PG | 0.3M | 2.0M |
| **Dienekes Plaza** | Android | API #4 (shared) | MySQL / Aurora MySQL | 1.0M | 5.0M |
| **Dienekes Plaza Web** | Web | API #4 (shared) | MySQL / Aurora MySQL | 0.1M | 1.0M |

---

## 2. Traffic Model Parameters
* **Stickiness (DAU / MAU):** `8.6%`
* **Average daily playtime:** `12 minutes` (`720 seconds`)
* **Request frequency per active player:** `0.15 req/s`
* **Daily peak multiplier:** `3.0x`
* **Traffic distribution across endpoints:**
  * `/stats`: `89.0%`
  * `/auth`: `9.4%`
  * `/payments`: `1.6%`

---

## 3. Availability and Resilience Requirements (SLA / DR)
* **Initial Availability (SLI):** `≥ 99.5%`
* **Recovery Point Objective (RPO):** `≤ 5 minutes`
* **Recovery Time Objective (RTO):** `≤ 15 minutes`
* **Data and Infrastructure Location:** Europe exclusively (GDPR compliance).

---

## 4. Resources and Organizational Constraints
* **Operations Team:** `22 Senior DevOps` + `22 Senior SRE` (44 engineers total).
* **Budget and Time:** No hard budget constraints; priority is maximum resilience, scalability, and operational clarity (*no over-engineering*).

---

## 5. Compliance and Continuous Audit Requirements (ISO/IEC 27001:2022)
* **Base Standard:** **ISO/IEC 27001:2022** (specifically controls in domain A.5 *Organizational* and A.8 *Technological*).
* **Evidence Collection Lead Time:** **< 1 person-hour** via automated reporting from AWS Security Hub and AWS Config.
* **Audit Log Integrity and Retention:** Log immutability (**WORM** — *Write Once, Read Many*) secured by **S3 Object Lock in Compliance mode** for a minimum retention of **365 days** (deletion or overwriting prevented even by the AWS Root account).
* **Identity and Access Management:** Complete elimination of static IAM keys for engineers; enforced short-lived STS session tokens with authentication via centralized IdP (**AWS IAM Identity Center** / SSO).
* **Automated Guardrail Rules (SCP):** Absolute blocking of public data storage resource creation (*S3 Block Public Access*) and prohibition of disabling audit monitoring (*CloudTrail*, *AWS Config*) enforced at the AWS Organizations level.
