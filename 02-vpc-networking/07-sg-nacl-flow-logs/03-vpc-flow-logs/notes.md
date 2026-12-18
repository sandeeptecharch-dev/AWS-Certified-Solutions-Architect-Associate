# 2.7.3 VPC Flow Logs: the visitor register of the ShopFast network

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [2.7.1 Security groups](../01-security-groups/notes.md), [2.7.2 Network ACLs](../02-network-acls/notes.md), [2.6 NAT Gateway](../../06-nat-gateway/notes.md) |
| **Estimated cost** | Creating a flow log is free. 💰 You pay for the **logs** (Mumbai, first 10 TB/month): **$0.67/GB** into CloudWatch Logs Standard ($0.335/GB in the Essentials class, formerly Infrequent Access), **$0.335/GB** delivered to S3 or Firehose (+$0.058/GB for Parquet), then storage and queries. Lab: a few MB = **well under $0.10** |
| **Learning outcomes** | Create flow logs at VPC / subnet / ENI level, pick a destination and a custom format, read every field of a record, find SG vs NACL problems, query with Logs Insights and Athena, and keep the bill small |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, Python tests on sample records). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> **Sunday, 2:10 AM.** ShopFast's NAT gateway bill alarm fired: 40 GB out in one hour, normal is 3 GB.
> Flow Logs (to S3, Parquet) answered in 10 minutes with one Athena query: one `orders-api` task, `pkt-srcaddr 10.0.17.42`, sending to `185.x.x.x:4444` through the NAT (`traffic-path = 8`). A crypto-miner, pulled in by a poisoned npm package.
> Without flow logs there is no "who talked to whom" after the fact. You can't turn them on retroactively.

---

## 2. 🧠 Simple analogy

The **visitor register and CCTV log** at the society's gates.

| Visitor register | VPC Flow Logs |
|---|---|
| Writes down **who** came, **which flat**, **when**, and whether the guard **let them in** | Source/destination IP and port, protocol, time, **ACCEPT / REJECT** |
| Does **not** open your bag | **No payload**, no URLs, no SQL. For contents use Traffic Mirroring |
| One line per visit, written up a few minutes later | One record per **flow** per **aggregation window** (1 or 10 min), delivered in ~5–10 min |
| You can keep a register for the **whole society, one building or one flat** | Flow log on a **VPC**, a **subnet** or a single **ENI** |
| You can't go back and register last week's visitors | Logs only start from the moment you **create** the flow log |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **VPC Flow Logs** capture IP traffic metadata for network interfaces (ENIs): EC2, ECS tasks, ALB/NLB, RDS, NAT gateway, Lambda in a VPC, interface endpoints, Transit Gateway attachments.
- **Scope:** create one on a **VPC** (all ENIs, even future ones), a **subnet**, or one **ENI**. Transit Gateway has its own flow logs too.
- **Filter:** `ACCEPT`, `REJECT` or `ALL`.
- **Destinations:** **CloudWatch Logs** (search, alarms; needs an IAM role; Standard or the cheaper Essentials class, formerly Infrequent Access), **Amazon S3** (cheap long-term, text or **Parquet**, query with Athena), **Amazon Data Firehose** (stream to OpenSearch, Splunk, a SIEM; can be another account).
- **Default record (version 2), 14 fields:**

```
version account-id interface-id srcaddr dstaddr srcport dstport protocol packets bytes start end action log-status
2 111122223333 eni-0a1b2c3d4e5f60718 49.36.120.15 10.0.0.25 51544 443 6 12 4210 1766046600 1766046660 ACCEPT OK
```

Read it as: *a customer at 49.36.120.15 opened HTTPS (TCP = protocol 6) to the ALB node 10.0.0.25; 12 packets, 4.2 KB; allowed.*

### 🟡 Intermediate

- **Custom format:** pick your fields and order with `${field}`. ShopFast's format adds v3–v5 fields that answer real questions:

| Field (version) | Answers |
|---|---|
| `vpc-id`, `subnet-id`, `instance-id` (v3) | Where is this ENI? |
| `tcp-flags` (v3) | Was it a new connection (SYN = 2) or a reset (RST = 4)? |
| `pkt-srcaddr`, `pkt-dstaddr` (v3) | The **real** source behind a NAT gateway or an EKS pod IP |
| `az-id` (v4) | Cross-AZ data cost, AZ incidents |
| `flow-direction` (v5) | `ingress` or `egress` on this ENI |
| `traffic-path` (v5) | Egress path: 1 same VPC, 2 IGW or gateway endpoint (older value), 3 VGW, 4/5 peering, 7 gateway endpoint, 8 IGW … |
| `pkt-src-aws-service`, `pkt-dst-aws-service` (v5) | Traffic to `S3`, `DYNAMODB`, `EC2` … (is it skipping your endpoint?) |
| `ecs-*` (v7) | ECS cluster, service and task behind the flow |
| `reject-reason` (v8) | `BPA` (VPC Block Public Access) or `EC` (encryption controls) |
| `instance-tag`, `next-hop-*` (v11, 2026) | Your own EC2 tag values and the next-hop ENI, subnet and AZ |
| `eks-*` (v12, Nov 2026) | EKS cluster, namespace, pod name and labels |

- **Aggregation interval:** 10 minutes (default) or **1 minute**. On Nitro instances it is always ≤ 1 minute.
- **Delivery delay:** about 5 minutes to CloudWatch Logs, about 10 minutes to S3 (best effort). Flow Logs are **not** a real-time IDS.
- **Reading SG vs NACL problems:**
  - Inbound `REJECT` only → SG or NACL inbound denied the request.
  - Inbound `ACCEPT` **and** outbound `REJECT` for the reply → the **NACL** dropped the reply (SGs never block replies).
  - **No record at all** on the destination ENI → the packet never arrived: routing, the source side, DNS.
- **What is NOT logged:** traffic to the Amazon DNS server (use Route 53 Resolver query logs), instance metadata (169.254.169.254), Amazon Time Sync, DHCP, Windows license activation, traffic to the VPC router's reserved IPs, mirrored traffic.

### 🔴 Advanced

- **A flow log can't be edited.** To change the format, destination or interval, create a new one, then delete the old.
- **S3 layout for scale:** Parquet + **Hive-compatible prefixes** + **per-hour partitions** make Athena queries 10–100× cheaper and faster than plain text. Use Athena **partition projection** so you never run `MSCK REPAIR`.
- **Same-account vs cross-account:** central security accounts receive flow logs from every account in S3 (bucket policy for `delivery.logs.amazonaws.com` with `aws:SourceAccount` / `aws:SourceArn` conditions) or through Firehose.
- **Who else reads flow data:** **GuardDuty** analyses VPC flow data from its own independent stream (you don't need to enable flow logs for it). **Amazon Security Lake** can collect flow logs in OCSF format. **CloudWatch Network Flow Monitor** gives near real-time TCP performance between workloads (paid per resource-hour; different job).
- **Volume math:** a busy ENI can produce one record per flow per minute. A 10M-user shop easily writes **1–3 TB of flow logs a month**. That is why ShopFast sends **ALL** to S3 (cheap) and only **REJECT** to CloudWatch (alarms).

---

## 4. 🗺️ Architecture diagram

### 4a. ShopFast flow log pipeline

```mermaid
flowchart LR
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16"]
    ENI1["ALB ENIs"]
    ENI2["ECS task ENIs"]
    ENI3["Aurora ENIs"]
    ENI4["NAT gateway ENIs"]
  end
  VPC -->|"ALL · custom v5 fields · 1 min"| S3[("S3 shopfast-flowlogs<br/>Parquet, hourly partitions<br/>→ Glacier IR after 30 d")]
  VPC -->|"REJECT only"| CW["CloudWatch Logs<br/>/shopfast/prod/vpc-flow-rejects<br/>30-day retention"]
  S3 --> ATH["Athena<br/>forensics, cost reports"]
  CW --> MF["Metric filter:<br/>REJECT to 5432"] --> AL["Alarm → SNS → on-call"]
  CW --> LI["Logs Insights<br/>top talkers, troubleshooting"]
  GD["GuardDuty<br/>(own flow data stream)"] -.-> VPC
```

### 4b. One flow seen through a NAT gateway

```
 ECS task 10.0.17.42  ──►  NAT ENI 10.0.0.150  ──►  IGW  ──►  185.220.x.x:4444
 Record on the NAT ENI, leg 1 (task -> NAT):
   srcaddr=10.0.17.42   pkt-srcaddr=10.0.17.42  dstaddr=10.0.0.150   pkt-dstaddr=185.220.x.x  dstport=4444
 Record on the NAT ENI, leg 2 (NAT -> internet):
   srcaddr=10.0.0.150   pkt-srcaddr=10.0.17.42  dstaddr=185.220.x.x  traffic-path=8 (IGW)  action=ACCEPT
 Record on the task ENI (egress):
   flow-direction=egress  traffic-path=1 (via a resource in this VPC: the NAT)  ~40 GB over the hour
 👉 srcaddr on leg 2 is the NAT. pkt-srcaddr is the real culprit.
```

---

## 5. ⚖️ When to use / when NOT to use

| Use VPC Flow Logs when… | Use something else when… |
|---|---|
| "Why does this connection time out?" (REJECT vs no record) | You need **packet contents** → **Traffic Mirroring** to an IDS |
| Security forensics: who talked to whom, when, how much | You need **HTTP** details (URL, status, user agent) → **ALB access logs**, **WAF logs** |
| Cost analysis: cross-AZ, NAT, top talkers | You need **DNS** queries → **Route 53 Resolver query logs** |
| Compliance: proof of network activity (PCI, SOC 2) | You want **threat detection** without building it → **GuardDuty** (its own data) |
| Checking that traffic uses your endpoints (`pkt-dst-aws-service`) | You need live latency / packet-loss between services → **CloudWatch Network Flow Monitor** |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **VPC → Your VPCs →** select `shopfast-prod` → **Flow logs** tab → **Create flow log**.
2. Filter **All**, interval **1 minute**, destination **Send to an Amazon S3 bucket**, ARN `arn:aws:s3:::shopfast-flowlogs-<YOUR_ACCOUNT_ID>`.
3. Log record format **Custom**: add `vpc-id subnet-id instance-id tcp-flags pkt-srcaddr pkt-dstaddr az-id flow-direction traffic-path pkt-dst-aws-service`.
4. Log file format **Parquet**, **Hive-compatible prefixes**, **Partition logs every hour**. Tag it. Create.
5. Second flow log: filter **Reject**, destination **CloudWatch Logs**, log group `/shopfast/prod/vpc-flow-rejects` (set retention to 30 days first), IAM role from 6c.

### 6b. AWS CLI 🟡

```bash
# Flow log for the whole VPC → S3, Parquet, hourly partitions, custom v5 format, 1-minute windows
aws ec2 create-flow-logs --resource-type VPC --resource-ids vpc-0prod1111aaaa --traffic-type ALL \
  --log-destination-type s3 --log-destination arn:aws:s3:::shopfast-flowlogs-<YOUR_ACCOUNT_ID>/prod/ \
  --max-aggregation-interval 60 \
  --destination-options FileFormat=parquet,HiveCompatiblePartitions=true,PerHourPartition=true \
  --log-format '${version} ${account-id} ${interface-id} ${srcaddr} ${dstaddr} ${srcport} ${dstport} ${protocol} ${packets} ${bytes} ${start} ${end} ${action} ${log-status} ${vpc-id} ${subnet-id} ${instance-id} ${tcp-flags} ${pkt-srcaddr} ${pkt-dstaddr} ${az-id} ${flow-direction} ${traffic-path} ${pkt-dst-aws-service}' \
  --tag-specifications 'ResourceType=vpc-flow-log,Tags=[{Key=Name,Value=shopfast-prod-all-s3},{Key=Project,Value=shopfast}]' \
  --query 'FlowLogIds[0]' --output text
# Expected: fl-0a1b2c3d4e5f67890

# REJECTs only → CloudWatch Logs (needs a role that vpc-flow-logs.amazonaws.com can assume)
aws ec2 create-flow-logs --resource-type VPC --resource-ids vpc-0prod1111aaaa --traffic-type REJECT \
  --log-destination-type cloud-watch-logs --log-group-name /shopfast/prod/vpc-flow-rejects \
  --deliver-logs-permission-arn arn:aws:iam::<YOUR_ACCOUNT_ID>:role/shopfast-flowlogs-to-cwl \
  --query 'FlowLogIds[0]' --output text
# Expected: fl-0b2c3d4e5f6789012

# Is it working? (DeliverLogsStatus should be SUCCESS)
aws ec2 describe-flow-logs --filter Name=resource-id,Values=vpc-0prod1111aaaa \
  --query 'FlowLogs[].[FlowLogId,TrafficType,LogDestinationType,DeliverLogsStatus]' --output table
# Expected: two rows, both SUCCESS

# Top 10 rejected sources in the last hour (Logs Insights from the CLI; returns a query ID)
aws logs start-query --log-group-name /shopfast/prod/vpc-flow-rejects \
  --start-time $(date -d '-1 hour' +%s) --end-time $(date +%s) \
  --query-string 'stats count(*) as rejects by srcAddr, dstPort | sort rejects desc | limit 10'
# Expected: { "queryId": "1a2b3c4d-..." }  → aws logs get-query-results --query-id <id>
```

More ready queries (Logs Insights + Athena): [code/cli/queries.md](code/cli/queries.md). Offline record explainer: [code/cli/flow_log_explain.py](code/cli/flow_log_explain.py). Cost estimator: [code/cli/flow_cost.py](code/cli/flow_cost.py).

```bash
python3 code/cli/flow_log_explain.py code/cli/sample-flow-records.txt
# Expected (first lines and part of the summary):
#   ✅ ACCEPT ingress 49.36.120.15:51544 -> 10.0.0.25:443 TCP (HTTPS)  12 pkts 4.1 KB  · SYN+FIN  on eni-0alb...
#   ❌ REJECT ingress 45.155.205.33:40112 -> 10.0.0.40:22 TCP (SSH)  1 pkts 60 B  · SYN  on eni-0web...
#   ...
#   🔎 NACL suspect on eni-0db...: request ... was ACCEPTed, but the reply to port 50210 was REJECTed ...
```

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) creates an encrypted, private S3 bucket with lifecycle rules, a VPC-wide **ALL → S3 Parquet** flow log, a **REJECT → CloudWatch** flow log with a least-privilege IAM role, a metric filter for rejected database connections, and an alarm to SNS.

```hcl
resource "aws_flow_log" "all_to_s3" {
  vpc_id                   = local.vpc_id
  traffic_type             = "ALL"
  log_destination_type     = "s3"
  log_destination          = "${aws_s3_bucket.flow_logs.arn}/${var.environment}/"
  max_aggregation_interval = 60
  log_format               = local.log_format          # custom v5 fields
  destination_options {
    file_format                = "parquet"
    hive_compatible_partitions = true
    per_hour_partition         = true
  }
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Flow logs **on every VPC in every account**, enforced by an AWS Config rule (`vpc-flow-logs-enabled`) and created by the account-vending pipeline.
- Ship to a **central log-archive account** S3 bucket: versioning, SSE-KMS, Object Lock (compliance mode) for PCI, no delete rights for workload accounts.
- The CloudWatch role trusts only `vpc-flow-logs.amazonaws.com` with `aws:SourceAccount` + `aws:SourceArn` conditions (confused-deputy protection).

### 📈 Scalability & HA
- Flow logs run outside your instances: **no CPU or bandwidth impact**, no agents.
- Delivery is **best effort**; `log-status = SKIPDATA` means some records were dropped. Don't build billing on them.
- S3 + Parquet + hourly partitions scale to many TB; CloudWatch Logs gets only the small REJECT stream.

### 👀 Monitoring & alerts
- Metric filter: `REJECT` with `dstport = 5432` from outside the app subnets → alarm (someone is knocking on the DB).
- Contributor Insights rule ($0.50/rule/month + events) for **top talkers** on the NAT gateway ENIs.
- Watch the flow log's own health: `DeliverLogsStatus` and `DeliverLogsErrorMessage` (wrong bucket policy or role = silent gap).

### 💰 Cost (Mumbai, December 2026)

Run `python3 code/cli/flow_cost.py --gb 2048` (2 TB of flow logs a month, 30-day retention):

| Design | Monthly (approx.) | Trade-off |
|---|---|---|
| A. ALL → CloudWatch Logs **Standard** ($0.67/GB) | **$1,380** 😱 | Easiest, alarms work, most expensive |
| B. ALL → CloudWatch Logs **Essentials** (formerly Infrequent Access, $0.335/GB) | **$700** | Cheapest ingest in Mumbai, Logs Insights works, but **no metric filters / alarms**, class can't be changed later |
| C. ALL → **S3 Parquet** ($0.335 + $0.058/GB + storage) | **$810** | Central archive account, Object Lock, Athena, Security Lake, Glacier tiers for multi-year retention |
| D. **C + REJECT-only → CloudWatch Standard** (≈ 3% of records) | **$855** | ShopFast's choice: cheap forensics **plus** alarms on rejects |
| Queries | Logs Insights $0.0067/GB scanned · Athena ~$5/TB scanned | Parquet + partitions scan far less |

Honest lesson: in Mumbai, design B is the cheapest per GB. ShopFast still picks D because PCI needs a **tamper-proof central archive** (S3 Object Lock in a log-archive account) and the security team needs **alarms**, which Essentials can't do.

Cost levers: a custom format with **only the fields you use**, **REJECT-only** to CloudWatch, VPC-level in prod but **ENI-level or off** in short-lived dev, a 600-second interval where 1-minute detail isn't needed, and an S3 lifecycle to Glacier Instant Retrieval after 30 days.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Turning flow logs on **after** the incident | No evidence for the past | Enable on every VPC from day 1 (org-wide) |
| ALL traffic to CloudWatch Logs in a busy VPC | A surprise four-figure bill | ALL → S3 Parquet, REJECT → CloudWatch |
| Log group with **"Never expire"** retention | Storage grows forever | Set retention (30–90 days) before the first log arrives |
| Reading `srcaddr` on a NAT ENI as "the attacker" | You blame the NAT gateway | Use `pkt-srcaddr` / `pkt-dstaddr` |
| Expecting DNS lookups in flow logs | Not there | Route 53 Resolver query logs |
| Trying to edit the format of a flow log | Not possible | Create a new one, then delete the old |
| S3 bucket policy without `delivery.logs.amazonaws.com` | `DeliverLogsStatus = FAILED`, silent gap | Use the policy in the Terraform code; check status |
| Expecting real-time alerts | 5–10 minute delay | GuardDuty for detection; flow logs for evidence and trends |

---

## 9. 🧪 Practice lab

[Lab 3 (Real-world)](../labs.md#-lab-3-real-world-find-the-attacker-in-flow-logs) turns on flow logs for the lab VPC, simulates a port scan and a blocked database call, and finds both with Logs Insights, then adds an alarm. Answers in [solutions.md](../solutions.md).

Free warm-up: run `flow_log_explain.py` on [sample-flow-records.txt](code/cli/sample-flow-records.txt) and say, for each REJECT, whether the SG or the NACL is more likely to blame.

---

## 10. 🎤 Interview & certification questions

1. **An app can't reach RDS. Flow logs on the RDS ENI show the inbound request as ACCEPT, and the outbound reply as REJECT. What's wrong?** The **NACL** of the RDS subnet blocks the reply (ephemeral ports). SGs are stateful and never block replies.
2. **Cheapest way to keep 1 year of flow logs for audits and query them sometimes?** S3 with **Parquet**, hourly partitions, lifecycle to Glacier Instant Retrieval; query with **Athena**.
3. **Can flow logs show the URL a user requested or the DNS name looked up?** No. Flow logs hold IP/port metadata only. Use ALB access logs / WAF logs for URLs and Route 53 Resolver query logs for DNS.
4. **Traffic goes through a NAT gateway. How do you find the private instance that sent it?** Use the custom field **`pkt-srcaddr`** on the NAT gateway's ENI records (or the source ENI's own egress records).
5. **You need to change the log format of an existing flow log. How?** You can't edit it. Create a new flow log with the new format, verify delivery, delete the old one.

---

## 11. 📝 Cheat sheet

- Scope: VPC / subnet / ENI (+ Transit Gateway). Filter: ACCEPT / REJECT / ALL.
- Destinations: CloudWatch Logs (needs IAM role) · S3 (text or Parquet) · Firehose.
- Interval 10 min or 1 min · delivery ~5 min (CWL) / ~10 min (S3) · can't edit, recreate.
- Default = 14 v2 fields. Must-add custom fields: `pkt-srcaddr`, `pkt-dstaddr`, `tcp-flags`, `flow-direction`, `traffic-path`, `az-id`.
- Not logged: Amazon DNS, IMDS, Time Sync, DHCP, license activation.
- ACCEPT in + REJECT out = NACL. REJECT in = SG or NACL. Nothing = route.
- Mumbai: CWL $0.67/GB · S3 $0.335/GB (+$0.058 Parquet) · Insights $0.0067/GB scanned.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next:** [labs.md](../labs.md) to practise all three, then the next topic, [2.8 VPC endpoints](../../08-vpc-endpoints/notes.md).
