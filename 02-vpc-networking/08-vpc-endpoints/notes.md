# 2.8 VPC Endpoints & PrivateLink: ShopFast's private road to AWS services

| | |
|---|---|
| **Level** | Beginner → Intermediate → Advanced (each part is labelled) |
| **Prerequisites** | [2.4 Route tables](../04-route-tables/notes.md), [2.6 NAT Gateway](../06-nat-gateway/notes.md); basic IAM policies; AWS CLI v2 signed in via `aws configure sso` |
| **Estimated cost** | Gateway endpoints (S3, DynamoDB): **free**. 💰 **Interface endpoints are NOT free:** ~$0.013 per hour **per AZ** + ~$0.01 per GB in `ap-south-1` (about $9.50/month per AZ, before data). Lab 2: ~$0.05–0.10 for one hour. Lab 3: ~$0.10–0.20 for one hour. Check the [PrivateLink pricing page](https://aws.amazon.com/privatelink/pricing/). |
| **Time** | 60–75 minutes with labs |

**🎓 Learning outcomes.** After this lesson you can:

1. Explain what a VPC endpoint is and why private servers need one.
2. Tell the two main types apart: **Gateway endpoint** (S3, DynamoDB, a route, free) and **Interface endpoint** (an ENI with a private IP, PrivateLink, paid).
3. Explain **AWS PrivateLink**, and how ShopFast can use a partner's service privately.
4. Build both from a private subnet with **no NAT and no Internet Gateway**, and prove the traffic stays private.
5. Lock S3 down with **endpoint policies** and **bucket policies** (`aws:SourceVpce`), and pick the cheapest design for each service.

> ⚠️ The scripts and Terraform in this lesson were written and checked offline (`terraform validate`, shell and Python syntax). They have **not been run against a live AWS account**. Read each script before you run it.

---

## 1. 🎯 Why this matters

> **Release night, 11:10 PM.** ShopFast's new **payments** service runs in a locked-down subnet: no NAT, no Internet Gateway, as the PCI (card security) auditors asked.
> The team added ECR interface endpoints so containers could pull images. The deploy still fails: `CannotPullContainerError`.
> The cause: ECR keeps image **layers in Amazon S3**. There was no **S3 gateway endpoint**, so the layers had no path. One free endpoint fixed it in two minutes.

A VPC endpoint is a small thing. Without the right one, a private subnet is an island.

---

## 2. 🧠 Simple analogy

The VPC is a gated housing society. AWS services (S3, SSM, CloudWatch) are **shops in the city**.

| Housing society | AWS |
|---|---|
| Going out by the main gate and the public road | Internet Gateway or NAT gateway → public AWS endpoint |
| A **private covered walkway** from the society straight to two big partner stores. A signboard at the junction says "Warehouse → this way" | **Gateway endpoint** (S3, DynamoDB). It is a **route** in your route table. Free |
| A **branch counter of the shop, opened inside your building**, with its own flat number | **Interface endpoint**. An ENI with a **private IP** inside your subnet. You pay rent per hour |
| The franchise system that lets any shop (even a private company) open a counter inside your society | **AWS PrivateLink** |
| The security guard at the counter's door | The **security group** on the interface endpoint |
| A rule board at the walkway: "only ShopFast boxes allowed" | The **endpoint policy** |

> 💡 **Interview tip:** **Gateway endpoint = S3 and DynamoDB** (a route, free). **Interface endpoint = PrivateLink and ENI** (a private IP, paid).

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Public AWS endpoints:** most AWS APIs live at public names like `s3.ap-south-1.amazonaws.com` and `ssm.ap-south-1.amazonaws.com`. Without help, a server needs internet access (IGW or NAT) to call them.
- **VPC endpoint:** a private way for servers in your VPC to reach AWS services (or other companies' services) **without** a public IP, an Internet Gateway or a NAT gateway. Traffic stays on the AWS network.
- **Three wins:** 🔐 security (no internet path), 💰 cost (skip NAT per-GB fees), 🧱 compliance (auditors love "no route to the internet").
- **Two types you must know:**

| | 🛣️ Gateway endpoint | 🏪 Interface endpoint |
|---|---|---|
| Services | **Only S3 and DynamoDB** | 100+ services: EC2 API, SSM, CloudWatch, Kinesis, ECR, STS, Secrets Manager, KMS… and partner services |
| How it works | Adds a **route** to your route table (destination = a prefix list `pl-…`) | Creates an **ENI** (Elastic Network Interface) with a **private IP** in your subnet |
| Powered by | Routing | **AWS PrivateLink** |
| Security group | ❌ None | ✅ Yes, on the ENI |
| Cost | **Free** | 💰 Per hour per AZ + per GB |

- **ENI (Elastic Network Interface):** a virtual network card in a subnet, with a private IP. An interface endpoint *is* one ENI per AZ you choose.
- **Prefix list (`pl-…`):** a managed list of IP ranges (for example, all S3 IPs in Mumbai). The gateway endpoint route uses it as its destination.

### 🟡 Intermediate

**Gateway endpoint (S3, DynamoDB)**

- You pick **route tables**, not subnets. AWS adds `pl-xxxx (com.amazonaws.ap-south-1.s3) → vpce-…` to each one.
- **Longest prefix match** (lesson 2.4): the prefix-list route is more specific than `0.0.0.0/0 → nat`, so S3 traffic takes the endpoint even when a NAT exists.
- **Same Region only.** A bucket in Singapore is not reached through a Mumbai gateway endpoint.
- **Only from inside the VPC.** On-premises networks (VPN, Direct Connect), peered VPCs and Transit Gateway **can't** use your gateway endpoint.
- No DNS change. Your app still calls `s3.ap-south-1.amazonaws.com`; the route table does the magic.

**Interface endpoint (PrivateLink)**

- You pick **subnets** (one per AZ). AWS creates one ENI in each, for example `10.0.16.45`.
- **Private DNS:** turn it on and the normal name `ssm.ap-south-1.amazonaws.com` resolves to the **private IP**. Your code and SDKs change nothing. Needs the VPC attributes `enableDnsSupport` and `enableDnsHostnames` = true.
- **Security group:** must allow **inbound TCP 443 (HTTPS)** from your app subnets or VPC CIDR. A wrong SG is the #1 cause of "endpoint created but timeouts."
- **Endpoint-specific names** also exist, like `vpce-0abc-xyz.ssm.ap-south-1.vpce.amazonaws.com`.
- **Reachable from outside the VPC:** on-premises (VPN/Direct Connect) and peered VPCs can use the private IP, with some DNS setup (Route 53 Resolver).
- **"EC2" here means the EC2 API** (`ec2.ap-south-1.amazonaws.com`), used by tools that call `DescribeInstances`. It is not how you reach instances.

**AWS PrivateLink**

- The technology behind interface endpoints. It lets you reach a service through **private IPs in your own VPC**, without the internet, peering, an IGW or a NAT.
- Works for **AWS services**, **your own services in another VPC or account**, and **partner SaaS** (for example, a payment gateway or monitoring tool listed on AWS Marketplace).
- **One-way:** your VPC opens connections to the service. The service can't open connections back into your VPC.
- **Overlapping CIDRs are fine.** You only see the endpoint's IP in your subnet, never the provider's network.

**Endpoint policies**

- A resource policy (JSON, like IAM) attached to the endpoint. It limits **what** can be done **through** it, for example "only these buckets."
- The default policy allows everything. It never *grants* access; IAM and bucket policies still must allow it.
- Pair it with a **bucket policy** that denies requests unless `aws:SourceVpce` = your endpoint ID.

### 🔴 Advanced

- **Interface endpoints for S3 and DynamoDB exist too.** Use them when on-premises or another Region must reach S3/DynamoDB privately. Inside the VPC, the **gateway endpoint is still the free default**. Many teams run both.
- **Bandwidth:** each interface endpoint ENI supports up to 10 Gbps per AZ, and scales automatically up to 100 Gbps. Gateway endpoints have no bandwidth limit to manage.
- **Containers on ECR from a private subnet need:** `ecr.api` + `ecr.dkr` (interface) + **S3 gateway** (image layers) + `logs` (container logs). Add `sts` if tasks use IAM roles via web identity, and `secretsmanager` / `kms` if they read secrets.
- **SSM Session Manager / Run Command from a private subnet needs:** `ssm`, `ssmmessages`, `ec2messages` (interface). Newer SSM agents need fewer, but creating all three is the safe choice.
- **Your own PrivateLink service:** the provider puts its app behind a **Network Load Balancer** (or Gateway Load Balancer) and creates an **endpoint service**. Consumers create interface endpoints to it. The provider can require **acceptance** and allow-list consumer accounts.
- **Cross-Region PrivateLink:** an interface endpoint can now connect to an endpoint service in another Region (extra hourly fee per remote Region). Confirm support per service.
- **Other endpoint types (exam awareness):** **Gateway Load Balancer endpoint** (sends traffic to firewall appliances), **Resource endpoint** and **Service-network endpoint** (VPC Lattice, for sharing databases or groups of services).
- **No CloudWatch metrics for gateway endpoints.** Interface endpoints publish metrics in namespace `AWS/PrivateLinkEndpoints`.

---

## 4. 🗺️ Architecture diagram

### 4a. The lab: private instance B, no NAT, no IGW

```mermaid
flowchart LR
  subgraph VPC["Demo VPC 10.0.0.0/16 · NO Internet Gateway, NO NAT"]
    subgraph PRIV["demo-private 10.0.16.0/20 (AZ-a)"]
      B["EC2 instance B<br/>10.0.16.25 only"]
      ENI["Interface endpoints<br/>ssm · ssmmessages · ec2messages<br/>ENIs 10.0.16.40-42 · SG: 443 from VPC"]
    end
    RT["rt demo-private<br/>10.0.0.0/16 → local<br/>pl-s3 → vpce-gw (gateway endpoint)"]
  end
  B -- "1. ssm.ap-south-1.amazonaws.com<br/>DNS → 10.0.16.40" --> ENI
  ENI -- "2. PrivateLink" --> SSM[("AWS Systems Manager")]
  B -- "3. aws s3 cp" --> RT
  RT -- "4. route to prefix list" --> S3[("Amazon S3<br/>shopfast-lab28 bucket")]
  B -. "5. curl google.com → times out (no internet path)" .-x NET(("Internet"))
```

### 4b. ShopFast production: endpoints in every app AZ

```mermaid
flowchart TB
  subgraph VPC["shopfast-prod 10.0.0.0/16 · ap-south-1"]
    direction TB
    subgraph AZA["AZ-a · app-a 10.0.16.0/20"]
      TA["checkout + payments tasks"]
      EA["Interface ENIs<br/>ecr.api · ecr.dkr · logs · monitoring<br/>ssm · secretsmanager · kms · sts"]
    end
    subgraph AZB["AZ-b · app-b 10.0.32.0/20"]
      TB["checkout + payments tasks"]
      EB["Interface ENIs (same list)"]
    end
    GW["Gateway endpoints (free)<br/>S3 + DynamoDB<br/>routes in rt-app-a/b/c"]
    PL["Interface endpoint → partner<br/>payment gateway (PrivateLink)"]
  end
  TA --> EA
  TB --> EB
  TA & TB --> GW
  TA & TB --> PL
  EA & EB --> AWS[("ECR, CloudWatch, SSM,<br/>Secrets Manager, KMS, STS")]
  GW --> DATA[("S3: images layers, receipts<br/>DynamoDB: carts, sessions")]
  PL --> PARTNER[("PayFastly NLB<br/>in the partner's VPC")]
```

**The concrete example, step by step (a payments task starts in AZ-b):**

| Step | What happens | Endpoint used |
|---|---|---|
| 1 | ECS asks ECR for the image manifest at `api.ecr.ap-south-1.amazonaws.com` | `ecr.api` interface (private DNS → `10.0.33.10`) |
| 2 | ECS pulls the manifest from `<ACCOUNT>.dkr.ecr...` | `ecr.dkr` interface |
| 3 | ECS downloads the image **layers** from S3 | **S3 gateway** (route `pl-s3 → vpce`) |
| 4 | The task reads the DB password | `secretsmanager` + `kms` interface |
| 5 | The task writes logs | `logs` interface |
| 6 | The task saves a cart to DynamoDB | **DynamoDB gateway** |
| 7 | The task charges a card with the payment partner | Interface endpoint to the partner's **PrivateLink** service |

No step touches the internet. The payments subnet has **no NAT and no IGW route**, and auditors can see it in one route table.

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not |
|---|---|---|
| Private servers read/write S3 or DynamoDB in the same Region | **Gateway endpoint** (free) | NAT (💰 per GB) or an interface endpoint (💰 for nothing) |
| On-premises or a peered VPC must reach S3 privately | **S3 interface endpoint** | Gateway endpoint (it can't be used from outside the VPC) |
| Private servers call SSM, CloudWatch, ECR, KMS, Kinesis, STS | **Interface endpoints** | Opening a NAT only for AWS APIs in a no-internet subnet |
| A few MB a day to an AWS API, and a NAT already exists | **NAT** is fine | 3-AZ interface endpoint (~$28/month) for tiny traffic |
| Terabytes a month of logs or image pulls | **Interface endpoints** (~$0.01/GB) | NAT (~$0.056/GB) |
| Use a partner's SaaS without the internet | **PrivateLink** (interface endpoint to their endpoint service) | Public internet + IP allow-lists |
| Expose your own service to 50 customer VPCs, CIDRs overlap | **PrivateLink endpoint service** behind an NLB | VPC peering (no overlap allowed, opens whole networks) |
| Two of your VPCs need full two-way network access | **VPC peering / Transit Gateway** (lesson 2.9) | PrivateLink (one service, one direction) |
| Send traffic through a firewall appliance | **Gateway Load Balancer endpoint** | Interface endpoint |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

You need the Demo VPC from earlier lessons with the private subnet `demo-private` and its route table `demo-private`. For this lesson the VPC has **no** IGW route and **no** NAT.

**Gateway endpoint for S3 (free):**

1. **VPC console → Endpoints → Create endpoint.**
2. Name `demo-s3-gw`. **Type:** AWS services. Search `s3`, pick `com.amazonaws.ap-south-1.s3` with **Type = Gateway**.
3. **VPC:** Demo VPC. **Route tables:** tick `demo-private`. **Policy:** Full access for now. Create.
4. Open **Route tables → demo-private → Routes**. You now see `pl-xxxx → vpce-…`. 🎉

**Interface endpoint for SSM (💰 paid):**

1. First create a security group `demo-vpce-sg`: inbound **HTTPS 443** from `10.0.0.0/16`.
2. **Endpoints → Create endpoint →** `com.amazonaws.ap-south-1.ssm` (Type = Interface).
3. **VPC:** Demo VPC. **Subnets:** `demo-private` only (one AZ keeps the lab cheap). **Security group:** `demo-vpce-sg`. **Enable private DNS name:** ✅.
4. Repeat for `ssmmessages` and `ec2messages`.
5. After ~2 minutes, instance B shows up in **Systems Manager → Fleet Manager** with no internet at all.
6. 🧹 **Cleanup:** delete the 3 interface endpoints (they bill every hour) and the gateway endpoint, then terminate B.

### 6b. AWS CLI 🟡

Full scripts: [`code/cli/`](code/cli/).

```bash
export AWS_REGION=ap-south-1

# Which services can I make endpoints for, and of which type? (free, read-only)
aws ec2 describe-vpc-endpoint-services --filters Name=service-type,Values=Gateway \
  --query 'ServiceDetails[].ServiceName' --output text
# Expected: com.amazonaws.ap-south-1.dynamodb  com.amazonaws.ap-south-1.s3

# Gateway endpoint for S3 on the private route table (FREE)
aws ec2 create-vpc-endpoint --vpc-id $VPC_ID --vpc-endpoint-type Gateway \
  --service-name com.amazonaws.ap-south-1.s3 --route-table-ids $RT_PRIVATE \
  --query VpcEndpoint.VpcEndpointId --output text
# Expected: vpce-0a1b2c3d4e5f67890

# See the new route: destination is a prefix list, target is the endpoint
aws ec2 describe-route-tables --route-table-ids $RT_PRIVATE \
  --query 'RouteTables[0].Routes[].[DestinationCidrBlock||DestinationPrefixListId, GatewayId]' --output text
# Expected: 10.0.0.0/16  local
#           pl-78a54011  vpce-0a1b2c3d4e5f67890

# Interface endpoint for SSM, one subnet, private DNS on (💰 ~$0.013/hour per AZ)
aws ec2 create-vpc-endpoint --vpc-id $VPC_ID --vpc-endpoint-type Interface \
  --service-name com.amazonaws.ap-south-1.ssm --subnet-ids $PRIV_SUBNET \
  --security-group-ids $VPCE_SG --private-dns-enabled \
  --query VpcEndpoint.VpcEndpointId --output text
# Expected: vpce-0f9e8d7c6b5a43210

# Its ENI and private IP inside your subnet
aws ec2 describe-network-interfaces --filters Name=interface-type,Values=vpc_endpoint \
  Name=vpc-id,Values=$VPC_ID --query 'NetworkInterfaces[].[PrivateIpAddress,Description]' --output text
# Expected: 10.0.16.40  VPC Endpoint Interface vpce-0f9e8d7c6b5a43210

# From instance B (via SSM Run Command): the public name now resolves to a private IP
./code/cli/test-from-b.sh
# Expected: ssm.ap-south-1.amazonaws.com -> 10.0.16.40 ; S3 download OK ; internet: TIMEOUT
```

> The prefix list ID (`pl-78a54011` above) is an example. Get yours with `aws ec2 describe-prefix-lists`.

### 6c. Terraform 🔴

Folder: [`code/terraform/`](code/terraform/). A private-only VPC with per-AZ route tables, S3 + DynamoDB gateway endpoints with policies, a list of interface endpoints, a locked-down bucket and an optional test instance.

```hcl
# Gateway endpoints: free, attached to every app route table
resource "aws_vpc_endpoint" "gateway" {
  for_each          = toset(["s3", "dynamodb"])
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for rt in aws_route_table.app : rt.id]
  policy            = each.key == "s3" ? data.aws_iam_policy_document.s3_endpoint.json : null
  tags              = { Name = "${var.name}-${each.key}-gw" }
}

# Interface endpoints: one ENI per AZ, private DNS, SG allows 443 from the VPC only
resource "aws_vpc_endpoint" "interface" {
  for_each            = toset(var.interface_services)   # ["ssm","ssmmessages","ec2messages","logs",...]
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = local.endpoint_subnet_ids        # dev: 1 AZ, prod: every AZ
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = true
  tags                = { Name = "${var.name}-${each.key}" }
}
```

---

## 7. 🏭 In production (ShopFast)

**ShopFast's endpoint list (prod, 3 AZs):**

| Endpoint | Type | Why |
|---|---|---|
| S3, DynamoDB | Gateway | Receipts, image layers, logs archive, carts. Free, huge volume |
| `ecr.api`, `ecr.dkr` | Interface | ECS/EKS image pulls on every deploy and scale-out |
| `logs`, `monitoring` | Interface | Container logs and custom metrics (terabytes a month) |
| `ssm`, `ssmmessages`, `ec2messages` | Interface | Session Manager instead of SSH; patching |
| `secretsmanager`, `kms`, `sts` | Interface | DB passwords, encryption, IAM roles for pods |
| `kinesis-streams` | Interface | Clickstream events from the frontend API |
| Payment partner | Interface (PrivateLink) | Card payments never cross the internet |

### 🔐 Security
- **Payments subnet has no NAT and no IGW route.** Everything it needs comes through endpoints. This is easy to prove to PCI auditors.
- **S3 endpoint policy** allows only ShopFast buckets (`shopfast-*`). A stolen credential can't copy data to an attacker's bucket through this path.
- **Bucket policy** on `shopfast-receipts` denies `GetObject`/`PutObject` unless `aws:SourceVpce` = the prod endpoint. Data can't be read from a laptop, even with valid keys.
- **Endpoint security group** allows **443 only from the app subnets**, not from `0.0.0.0/0`.
- **Gotcha:** with endpoints, `aws:SourceIp` conditions stop working (the source is a private IP). Use `aws:SourceVpce` or `aws:SourceVpc`.

### 📈 Scalability & HA
- Interface endpoints in **every AZ that runs tasks**. If an AZ has no endpoint ENI, its traffic crosses AZs (extra cost) or fails if private DNS points nowhere useful.
- Gateway endpoints are attached to **all three** per-AZ app route tables (`rt-app-a/b/c`). Forget one, and that AZ silently goes back through the NAT.
- Interface endpoints scale to 100 Gbps per AZ on their own. Nothing to size.
- **Many VPCs?** ShopFast puts shared interface endpoints in a **shared-services VPC** (`10.100.0.0/16`) and shares them through Transit Gateway + Route 53 private hosted zones. One set of endpoints instead of 20. (Lesson 2.9.)

### 👀 Monitoring & alerts
- CloudWatch namespace **`AWS/PrivateLinkEndpoints`**: `BytesProcessed` (cost trend), `PacketsDropped` (SG/NACL problem), `ActiveConnections`, `RstPacketsReceived`.
- Gateway endpoints have no metrics. Use **VPC Flow Logs** (traffic to the S3 prefix list) and **S3 server access logs / CloudTrail data events**, which show the `vpcEndpointId`.
- **CloudTrail + EventBridge** alert on `DeleteVpcEndpoints` and `ModifyVpcEndpoint` (policy changes) in prod.
- **AWS Config** rule: VPCs must have an S3 gateway endpoint.

### 💰 Cost (ap-south-1, approx.)
- **Gateway endpoints:** $0. Always create them.
- **Interface endpoint:** ~$0.013/hour × 3 AZs × 730 hours ≈ **$28.50/month each**, plus ~$0.01/GB.
- ShopFast prod runs ~12 interface endpoints × 3 AZs ≈ **$340/month**. They replaced ~60 TB/month of NAT traffic (~$3,400 at $0.056/GB). Net saving ≈ $2,400/month after the $600 of endpoint data fees.
- **Break-even rule:** one 3-AZ interface endpoint pays for itself above ~620 GB/month that would otherwise go through NAT. Below that, if a NAT already exists, keep the NAT. Use [`code/cli/endpoint_cost.py`](code/cli/endpoint_cost.py).
- **Dev and staging:** interface endpoints in **one AZ** only, and only the ones you need.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | Symptom | Fix |
|---|---|---|
| Gateway endpoint not attached to every private route table | One AZ still pays NAT fees, or fails in a no-NAT subnet | Attach it to **all** app/data route tables |
| ECR interface endpoints but **no S3 gateway endpoint** | `CannotPullContainerError` on layers | Add the S3 gateway endpoint |
| Interface endpoint SG doesn't allow 443 from the app | Timeouts to `ssm`/`logs` though the endpoint is *Available* | SG inbound TCP 443 from app subnets |
| Private DNS off (or VPC DNS hostnames off) | Name resolves to a public IP; no internet → timeout | `--private-dns-enabled`; VPC `enableDnsSupport` + `enableDnsHostnames` = true |
| Expecting on-prem / peered VPC to use the S3 gateway endpoint | Traffic fails or goes via internet | Use an **S3 interface endpoint** for them |
| Bucket in another Region | Requests skip the endpoint (NAT bill) or time out | Same-Region bucket, or a NAT / interface endpoint path |
| Bucket policy with `aws:SourceIp` = VPC CIDR | Denied: requests through an endpoint don't match | Use `aws:SourceVpce` |
| Bucket policy deny `s3:*` without `aws:SourceVpce` exceptions | Admins and Terraform lock themselves out | Deny only data actions, or except an admin role |
| SSM endpoints: only `ssm` created | Instance shows offline, sessions fail | Create `ssm`, `ssmmessages`, `ec2messages` |
| Interface endpoint in 1 AZ in prod | Cross-AZ fees; AZ outage breaks AWS API calls | One subnet per AZ that runs workloads |
| Forgetting interface endpoints in dev | $9.50/month each per AZ, forever | Tag, budget alert, `terraform destroy` |

---

## 9. 🧪 Practice lab

Three exercises are in [labs.md](labs.md), with answers in [solutions.md](solutions.md). Each ends with a 🧹 cleanup that **deletes the endpoints, terminates instances and deletes the lab bucket**.

| Lab | Level | Cost |
|---|---|---|
| 1. Pick the endpoint and trace the packet (paper + free read-only CLI) | Easy | Free |
| 2. Private instance B, no NAT, no IGW: SSM through interface endpoints, S3 through a gateway endpoint (CLI) | Medium | 💰 ~$0.05–0.10 for one hour |
| 3. ShopFast lockdown: endpoint policy + `aws:SourceVpce` bucket policy + CloudWatch Logs endpoint (Terraform) | Real-world | 💰 ~$0.10–0.20 for one hour |

---

## 10. 🎤 Interview & certification questions

1. **EC2 instances in a private subnet with no NAT must read objects from S3 in the same Region. Cheapest secure option?** An **S3 gateway endpoint** on the private route table. Free, no internet.
2. **Same need, but on-premises servers over Direct Connect must also reach S3 privately. What changes?** Add an **S3 interface endpoint**. Gateway endpoints can't be used from outside the VPC.
3. **You created an SSM interface endpoint but instances still show "offline". Name two causes.** The endpoint SG doesn't allow 443 from the instances, private DNS is off (or VPC DNS hostnames are off), or `ssmmessages`/`ec2messages` endpoints are missing.
4. **A SaaS provider wants to offer its API to 200 customers' VPCs privately, and CIDRs overlap. What do they build?** An **NLB + VPC endpoint service (PrivateLink)**. Customers create interface endpoints.
5. **How do you make sure a bucket can only be used from your VPC?** Bucket policy: deny data actions when `aws:SourceVpce` ≠ your endpoint ID, plus an endpoint policy that allows only your buckets.

**🧠 Remember:** Gateway endpoint = **S3 and DynamoDB** (route table, free). Interface endpoint = **PrivateLink and ENI** (private IP, SG, paid).

---

## 11. 📝 Cheat sheet

Quick revision is in [cheatsheet.md](cheatsheet.md).

---

**Next:** 2.9 VPC peering, Transit Gateway & hybrid (VPN / Direct Connect). Endpoints connect a VPC to **one service**; next we connect **whole networks**, and share one set of endpoints across 20 ShopFast VPCs.
