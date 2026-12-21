# 11.2.1 AWS Systems Manager: the estate office that runs every flat without master keys

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [Topic README](../README.md); EC2 basics; IAM roles; [2.7 security groups](../../../02-vpc-networking/07-sg-nacl-flow-logs/01-security-groups/notes.md) |
| **Estimated cost** | On **EC2**: Session Manager, Run Command, Patch Manager, State Manager, Inventory and standard parameters are **free**. 💰 Advanced parameter $0.05/month; Automation **$0.002 per step** (the old 100,000-step free tier ended 31 Dec 2025); hybrid/multicloud nodes $0.05 per session and $0.002 per Run Command (since 30 Sep 2026). Lab: one t3.micro (free tier, else ~$0.0112/hour) + public IPv4 $0.005/hour |
| **Learning outcomes** | Make EC2 a managed node, replace SSH and bastions with Session Manager, run commands on 500 servers safely, patch on a schedule, store config in Parameter Store, and fix things automatically with Automation runbooks |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `fleet_check.py --sample`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> A critical OpenSSL bug was announced on a Tuesday. ShopFast had **380 EC2 servers**.
> The old way: a bastion host, one shared `.pem` key, and an engineer looping `ssh` over a spreadsheet of IPs. It took **3 days**, and 41 servers were missed because they were not in the spreadsheet.
> The new way: every server is a **Systems Manager managed node**. One Patch Manager run, **25 % of the fleet at a time**, finished in **4 hours**, with a compliance report for the auditors. Port 22 is now closed everywhere.

---

## 2. 🧠 Simple analogy

The **estate manager's office** of our gated housing society (the VPC).

| Estate office | Systems Manager |
|---|---|
| Every flat has an **intercom** wired to the office | The **SSM Agent** on every server, calling out to Systems Manager over HTTPS |
| The office talks to a flat over the intercom. **Nobody gets a master key** | **Session Manager**: a shell over the agent's outbound connection. No SSH keys, no port 22, no bastion |
| One **announcement** reaches every flat in Building B | **Run Command**: one command, 500 servers, with a speed limit |
| **Maintenance Sunday**: plumbers visit a quarter of the flats each hour | **Patch Manager** + **maintenance windows** |
| The **notice board** with Wi-Fi password (in a sealed envelope) and gate timings | **Parameter Store** (plain and encrypted settings) |
| The **standing rules** checked every week ("fire extinguisher present?") | **State Manager** associations |
| The **flat register**: who lives where, what appliances they have | **Inventory** + **Fleet Manager** |
| The **emergency drill card**: step 1 shut gas, step 2 call guard, step 3… | **Automation runbooks** |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- **Systems Manager (SSM)** is not one service. It is a toolbox of ~20 tools for **operating servers and AWS resources at scale**. The old name was "Simple Systems Manager", which is why APIs and the agent still say `ssm`.
- **Managed node:** any machine Systems Manager can control: EC2, on-premises servers, edge devices, and (since July 2026) **Azure VMs** through a Cloud Connector.
- **The 3 things a node needs** (remember **A-R-N**):
  1. **A**gent: the **SSM Agent**, pre-installed on Amazon Linux 2/2023, Ubuntu, Windows Server and macOS AMIs from AWS.
  2. **R**ole: permission to talk to Systems Manager. Either an **instance profile** with `AmazonSSMManagedInstanceCore`, or **Default Host Management Configuration (DHMC)** for the whole Region.
  3. **N**etwork: outbound **HTTPS (443)** to the `ssm`, `ssmmessages` and `ec2messages` endpoints, through an internet gateway, NAT gateway, or **VPC interface endpoints** (lesson [2.8](../../../02-vpc-networking/08-vpc-endpoints/notes.md)).
- The agent **calls out**. Systems Manager never connects in. So the security group needs **zero inbound rules**.
- **The tools you use most:**

| Tool | One line | ShopFast use |
|---|---|---|
| **Session Manager** | Browser or CLI shell without SSH | Engineers debug `orders-api` hosts; every keystroke logged |
| **Run Command** | Run a script on many nodes at once | Rotate logs, restart a service, collect diagnostics |
| **Patch Manager** | Scan and install OS patches by baseline | Security patches every Sunday 02:00 IST |
| **Parameter Store** | Store config and secrets by path | `/shopfast/prod/orders-api/LOG_LEVEL` |
| **State Manager** | Keep nodes in a desired state on a schedule | Agent update weekly, inventory every 30 min |
| **Automation** | Multi-step runbooks for AWS resources | Restart a stuck instance, fix an open security group |
| **Fleet Manager / Inventory** | See every node, its OS, software, files | "Which servers still run OpenSSL 3.0.x?" |

### 🟡 Intermediate

- **Session Manager in detail:**
  - Access is pure **IAM**: `ssm:StartSession` on the instance (limit by tag: `ssm:resourceTag/Environment = prod`) and on the document `SSM-SessionManagerRunShell`.
  - **Session preferences** (one document per account per Region): log to **CloudWatch Logs** and/or **S3**, **KMS-encrypt** the session channel, idle timeout, max duration, run as a specific OS user.
  - **Port forwarding:** `AWS-StartPortForwardingSession` (a port on the instance) and `AWS-StartPortForwardingSessionToRemoteHost` (through the instance to **Aurora** in a private subnet). Developers reach a private DB with no bastion and no public IP.
  - Needs the **Session Manager plugin** on the laptop for the CLI. The console needs nothing.
- **Run Command safety:** `--max-concurrency 10%` and `--max-errors 5%` stop a bad script from breaking the whole fleet. Target by **tag**, not by instance ID lists.
- **Patch Manager words:**
  - **Patch baseline:** which patches are approved (e.g. Security, Critical/Important, auto-approve after 7 days). AWS gives default baselines; production defines its own.
  - **Patch group:** tag `Patch Group` (or `PatchGroup`) that links instances to a baseline.
  - **Operation:** `Scan` (report only) or `Install` (install + optional reboot).
  - **Maintenance window:** a schedule (`cron(0 2 ? * SUN *)` in `Asia/Kolkata`) with targets and tasks.
  - **Patch policies** in **Quick Setup**: one policy that patches across all accounts and Regions of an AWS Organization.
- **Parameter Store:**

| | Standard | Advanced |
|---|---|---|
| Price | **Free** | 💰 $0.05 per parameter per month |
| Max size | 4 KB | 8 KB |
| Max count | 10,000 per account per Region | 100,000 |
| Parameter policies (expiry, notifications) | ❌ | ✅ |
| Throughput | Default ~40 TPS; "higher throughput" setting up to 10,000 TPS 💰 $0.05 per 10k calls | Same |

  - Types: `String`, `StringList`, `SecureString` (KMS-encrypted).
  - **Hierarchies:** `/shopfast/prod/orders-api/*`. IAM can allow a whole path; `GetParametersByPath` loads a whole app's config.
  - **Public parameters** from AWS: `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64` always points to the newest AMI.
  - **Parameter Store vs Secrets Manager:** Parameter Store for config and simple secrets (free). Secrets Manager when you need **automatic rotation**, cross-account sharing or bigger secrets (lesson [11.1.3](../../01-data-security-acm-kms-secrets/03-secrets-manager/notes.md)).
- **State Manager:** an **association** = document + targets + schedule. If a node drifts (agent removed, CloudWatch agent stopped), the next run fixes it.

### 🔴 Advanced

- **Default Host Management Configuration (DHMC):** one Region-level setting. Systems Manager assumes a role (`AmazonSSMManagedEC2InstanceDefaultPolicy`) for **every** EC2 instance that uses **IMDSv2**, even with no instance profile. No more "someone forgot the profile, so this server is invisible". Turn it on once per account and Region (Quick Setup can do it for the whole Organization).
- **Automation runbooks:** YAML/JSON documents with steps like `aws:executeAwsApi`, `aws:runCommand`, `aws:executeScript` (Python/PowerShell), `aws:approve` (wait for a human), `aws:branch`.
  - Hundreds of AWS-owned runbooks: `AWS-RestartEC2Instance`, `AWS-CreateImage`, `AWS-DisableIncomingSSHOnPort22`, `AWSSupport-TroubleshootSSH`, `AWS-PatchInstanceWithRollback`.
  - **AWS Config remediation** and **EventBridge** both trigger runbooks (Lab 3 uses this).
  - 💰 $0.002 per step + $0.00003 per second of `aws:executeScript`. Since 1 Jan 2026 there is **no free tier** for existing accounts, so a runbook with 5 steps run every 5 minutes on 50 instances is not "free" any more: 5 × 288 × 50 × 30 × $0.002 ≈ **$4,320/month**. Check high-frequency State Manager associations that call Automation.
- **Just-in-time node access:** engineers request access to production nodes, an approver says yes, access expires automatically. 💰 $0.0137 per node-hour (first 72,000 hours), with a free trial per account.
- **Hybrid and multicloud:** on-premises servers use a **hybrid activation** (`mi-…` IDs); Azure VMs use a Cloud Connector. Since 30 June 2026 there is **no per-node tier fee**; since 30 Sep 2026 sessions cost $0.05 and Run Command $0.002 per invocation on non-EC2 nodes. EC2 stays free.
- **Unmanaged-node diagnosis (Sept 2026):** the console's **Diagnose** checks network, IAM, agent version, status checks, OS config, DHMC and hybrid activation, and offers a runbook to fix many issues.
- **Change Manager and Incident Manager** are closed to new customers. Use **OpsCenter** (OpsItems), Change Calendar and maintenance windows instead.
- **Multi-account:** delegated administrator in AWS Organizations, Quick Setup configurations, Explorer and OpsCenter aggregate across accounts.

---

## 4. 🗺️ Architecture diagram

### 4a. How an engineer reaches a private server (no SSH, no bastion)

```mermaid
flowchart LR
  ENG["Engineer laptop<br/>aws ssm start-session"] -->|"HTTPS + IAM (SSO role)"| SSM["Systems Manager<br/>ap-south-1"]
  subgraph VPC["shopfast-prod VPC 10.0.0.0/16"]
    subgraph APP["private app subnet 10.0.16.0/20"]
      EC2["orders-api EC2<br/>SSM Agent<br/>SG: NO inbound rules"]
    end
    EP["VPC endpoints<br/>ssm · ssmmessages · ec2messages"]
  end
  EC2 -->|"outbound 443 only"| EP --> SSM
  SSM -->|"transcript (KMS)"| CWL["CloudWatch Logs<br/>/shopfast/prod/ssm-sessions"]
  SSM -.->|"StartSession API call"| CT["CloudTrail"]
  EC2 -->|"port forward 5432"| DB[("Aurora orders")]
```

### 4b. Patch Sunday for 380 servers

```
 Maintenance window  shopfast-prod-patching   cron(0 2 ? * SUN *)  Asia/Kolkata, 3 h, cutoff 1 h
      │ targets: tag "Patch Group" = shopfast-al2023
      ▼
 Task: AWS-RunPatchBaseline  Operation=Install  RebootOption=RebootIfNeeded
      │ max-concurrency 25 %   max-errors 10 %
      ▼
 ┌─ batch 1 (95) ─┐  ┌─ batch 2 (95) ─┐  ┌─ batch 3 (95) ─┐  ┌─ batch 4 (95) ─┐
 │ ALB drains,    │→ │ only starts if │→ │ …              │→ │ …              │
 │ patch, reboot  │  │ < 10 % failed  │  │                │  │                │
 └────────────────┘  └────────────────┘  └────────────────┘  └────────────────┘
      ▼
 Patch compliance → Config rule ec2-managedinstance-patch-compliance-status-check → Security Hub
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not this | Why |
|---|---|---|---|
| Shell on a server | **Session Manager** | SSH + bastion + `.pem` keys | No open ports, IAM + MFA, every command logged |
| Reach a private Aurora from a laptop | Session Manager **port forwarding** | Public DB endpoint, VPN for one dev | Zero inbound rules, temporary |
| Same command on 200 servers | **Run Command** with rate control | `for ip in …; do ssh …` | Tag targets, concurrency, error limits, output in S3/CWL |
| OS patches | **Patch Manager** + maintenance window | Cron `yum update -y` on each box | Baselines, compliance reports, safe batches |
| App config / feature flags | **Parameter Store** (or AppConfig for safe rollouts) | Values baked into AMIs or `.env` files | Change without redeploy, IAM per path |
| Password that must rotate | **Secrets Manager** | Parameter Store SecureString | Built-in rotation |
| Containers on Fargate / Lambda | Their own tools (ECS Exec, which uses SSM under the hood; Lambda has no server) | Patch Manager | There is no OS for you to patch |
| Config management of complex OS state | State Manager + Ansible playbooks (`AWS-ApplyAnsiblePlaybooks`) | Hand-written Run Command scripts | Idempotent, repeatable |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **IAM → Roles → Create role:** trusted entity EC2, policy `AmazonSSMManagedInstanceCore`, name `shopfast-lab112-ssm-role`.
2. **EC2 → Launch instance:** Amazon Linux 2023, t3.micro, **Proceed without a key pair**, security group with **no inbound rules**, Advanced → IAM instance profile = the role, Metadata version = **V2 only**.
3. **Systems Manager → Fleet Manager:** after 1–3 minutes the instance appears as **Online**.
4. **Session Manager → Start session** → pick the instance → a shell in the browser.
5. **Session Manager → Preferences:** CloudWatch logging on, KMS encryption on, idle timeout 20 minutes.
6. **Parameter Store → Create parameter:** `/shopfast/lab/orders-api/LOG_LEVEL` = `INFO`.

### 6b. AWS CLI 🟡

```bash
# Which nodes can Systems Manager reach right now?
aws ssm describe-instance-information --region ap-south-1 \
  --query 'InstanceInformationList[].[InstanceId,PingStatus,PlatformName,AgentVersion]' --output table
# Expected: | i-0abc123... | Online | Amazon Linux | 3.3.x |

# Open a shell (needs the Session Manager plugin installed locally)
aws ssm start-session --region ap-south-1 --target i-0abc123def4567890
# Expected: "Starting session with SessionId: you@example-0a1b2c..." then a sh-5.2$ prompt

# Port-forward a private Aurora to localhost:5432 through that instance
aws ssm start-session --region ap-south-1 --target i-0abc123def4567890 \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters '{"host":["orders.cluster-xyz.ap-south-1.rds.amazonaws.com"],"portNumber":["5432"],"localPortNumber":["5432"]}'
# Expected: "Port 5432 opened for sessionId ..." → psql -h localhost works

# Run a command on every orders-api server, 10 % at a time, stop after 5 % errors
aws ssm send-command --region ap-south-1 --document-name AWS-RunShellScript \
  --targets Key=tag:Service,Values=orders-api --max-concurrency 10% --max-errors 5% \
  --parameters 'commands=["systemctl restart orders-api","systemctl is-active orders-api"]' \
  --query Command.CommandId --output text
# Expected: a command ID like 4f1c2a3b-....

# Read the output of one invocation
aws ssm get-command-invocation --region ap-south-1 --command-id <COMMAND_ID> --instance-id i-0abc123def4567890 \
  --query '{Status:Status,Out:StandardOutputContent}'
# Expected: {"Status": "Success", "Out": "active\n"}

# Store a setting and an encrypted secret, then read the whole path
aws ssm put-parameter --region ap-south-1 --name /shopfast/prod/orders-api/LOG_LEVEL --type String --value INFO
aws ssm put-parameter --region ap-south-1 --name /shopfast/prod/orders-api/PAYMENT_API_KEY --type SecureString \
  --key-id alias/shopfast-data --value '<REAL_VALUE>'
aws ssm get-parameters-by-path --region ap-south-1 --path /shopfast/prod/orders-api --with-decryption \
  --query 'Parameters[].[Name,Type]' --output table
# Expected: {"Version": 1, "Tier": "Standard"} twice, then a table with both names

# Newest Amazon Linux 2023 AMI, from an AWS public parameter
aws ssm get-parameter --region ap-south-1 \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 --query Parameter.Value --output text
# Expected: ami-0123456789abcdef0

# Patch compliance of the fleet
aws ssm describe-instance-patch-states-for-patch-group --region ap-south-1 --patch-group shopfast-al2023 \
  --query 'InstancePatchStates[].[InstanceId,MissingCount,FailedCount]' --output table
# Expected: one row per instance; MissingCount 0 after Patch Sunday

# Run an AWS-owned Automation runbook (restart an instance)
aws ssm start-automation-execution --region ap-south-1 --document-name AWS-RestartEC2Instance \
  --parameters InstanceId=i-0abc123def4567890 --query AutomationExecutionId --output text
# Expected: an execution ID; 💰 2 steps × $0.002
```

Lab scripts: [code/cli/ssm-lab.sh](code/cli/ssm-lab.sh), [code/cli/cleanup.sh](code/cli/cleanup.sh). Helper: [code/cli/fleet_check.py](code/cli/fleet_check.py) joins EC2, SSM and patch data and tells you which servers are **unmanaged** (and why), **stale** or **unpatched**.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds the ShopFast baseline: instance role and profile (reads only its own parameter path), optional DHMC, Session Manager preferences (logged, KMS, 20-minute idle timeout), the `/shopfast/<env>/orders-api/` parameters, a Security-only patch baseline, a Sunday 02:00 IST maintenance window patching 25 % at a time, and State Manager associations.

```hcl
resource "aws_ssm_maintenance_window_task" "install_patches" {
  task_type       = "RUN_COMMAND"
  task_arn        = "AWS-RunPatchBaseline"
  max_concurrency = "25%"   # never more than a quarter of the fleet at once
  max_errors      = "10%"   # stop the rollout if 1 in 10 fails
  # ...
}

resource "aws_ssm_parameter" "payment_api_key" {
  type      = "SecureString"
  value     = "CHANGE_ME_WITH_CLI"
  lifecycle { ignore_changes = [value] } # real value set with the CLI, never in Git or state
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- **Port 22 closed everywhere.** An SCP or Config rule (`restricted-ssh`) flags any security group that opens it. No bastion hosts, no shared `.pem` keys.
- IAM for sessions: engineers get `ssm:StartSession` only on `Environment=staging`; production needs **just-in-time node access** with an approver.
- Session preferences: CloudWatch Logs + S3, **KMS-encrypted**, idle timeout 20 min, max 60 min.
- Parameter Store paths per service and environment; each task/instance role reads only its own path. SecureStrings use the 11.1 customer managed key.
- Turn on **DHMC** and require **IMDSv2** so no server is ever invisible.

### 📈 Scalability & HA
- Systems Manager is a Regional, managed service; the agent retries if the network blips.
- Private subnets reach it through **interface endpoints** in every AZ, so patching still works if a NAT gateway is down.
- Rate controls on every fleet-wide action. Patch in waves: staging Saturday, production Sunday, DR Region Monday.
- For Auto Scaling groups, prefer **baking patched AMIs** (EC2 Image Builder) and rolling the group. Use Patch Manager for long-lived servers.

### 👀 Monitoring & alerts
- Config managed rules: `ec2-instance-managed-by-systems-manager`, `ec2-managedinstance-patch-compliance-status-check`.
- EventBridge on `EC2 Command Status-change Notification` (Failed) and maintenance window task failures → SNS → on-call.
- CloudTrail shows every `StartSession`, `SendCommand` and `PutParameter`: who did what to which server.
- Weekly `fleet_check.py` (or Fleet Manager's "unmanaged" view) in the ops review.

### 💰 Cost
- ShopFast's 380 EC2 nodes: Session Manager, Run Command, Patch Manager, State Manager, Inventory = **$0**.
- Parameter Store: 600 standard parameters = **$0**. Only 3 advanced parameters (8 KB certificates chain) = **$0.15/month**.
- Session logs: ~2 GB/month in CloudWatch Logs (Mumbai Standard $0.67/GB) ≈ **$1.34/month**.
- Automation: the remediation runbook runs ~40 times a month × 3 steps ≈ **$0.24**. Watch associations that run Automation every few minutes.
- Removing 2 bastion hosts (t3.small × 2 + EIPs) saved ~$40/month and a whole class of incidents.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| No instance profile and DHMC off | Instance never shows in Fleet Manager | Attach `AmazonSSMManagedInstanceCore` or turn on DHMC |
| Private subnet, no NAT, no endpoints | Agent can't reach SSM: "ConnectionLost" | Add `ssm`, `ssmmessages`, `ec2messages` interface endpoints |
| IMDSv1 with DHMC | DHMC ignores the instance | Require IMDSv2 |
| Session logging "on" but instance role can't write to the log group/KMS key | Sessions fail to start or are not logged | Give the instance role `logs:PutLogEvents` and `kms:Decrypt/GenerateDataKey` |
| Run Command with no rate control | A bad script restarts every server at once | `--max-concurrency 10%`, `--max-errors 5%` |
| `RebootIfNeeded` on a single, non-redundant server at noon | Outage | Maintenance windows + at least 2 instances behind the ALB |
| Secrets as `String` instead of `SecureString` | Plaintext in console and API output | Always `SecureString` with a CMK |
| Expecting Automation to be free | Surprise bill after 2025 free-tier change | Count steps × runs; avoid "every 5 minutes" Automation associations |
| Hitting Parameter Store throughput at deploy time (`ThrottlingException`) | Containers fail to start | Cache values in the app, or enable higher throughput |

---

## 9. 🧪 Practice lab

[Lab 1 (Easy)](../labs.md#-lab-1-easy-a-server-with-no-ssh-key-systems-manager) builds a t3.micro with **no key pair and no inbound rule**, opens a Session Manager shell, stores two parameters, runs a command and a patch scan, and runs `fleet_check.py`. Labs 2 and 3 reuse this instance. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **Security wants no inbound SSH anywhere, but engineers still need shell access to private EC2. How?** Session Manager: SSM Agent + `AmazonSSMManagedInstanceCore` (or DHMC) + VPC endpoints. IAM controls who can start sessions; transcripts go to CloudWatch Logs/S3 with KMS.
2. **An instance in a private subnet with no NAT doesn't appear in Fleet Manager. What do you check?** Agent running, IAM role, and network: interface endpoints for `ssm`, `ssmmessages`, `ec2messages` with private DNS, and an SG allowing 443 to them.
3. **How do you patch 400 instances without taking the site down?** Patch baseline + patch groups + maintenance window running `AWS-RunPatchBaseline` with `max-concurrency 25%` and `max-errors 10%`, instances spread across AZs behind an ALB.
4. **Parameter Store or Secrets Manager for a database password that must change every 30 days?** Secrets Manager (built-in rotation). Parameter Store for config and static secrets, free in the standard tier.
5. **A developer needs to query a private Aurora cluster from a laptop for one hour. Least-effort secure way?** Session Manager port forwarding (`AWS-StartPortForwardingSessionToRemoteHost`) through a managed instance, with time-limited IAM access.

---

## 11. 📝 Cheat sheet

- Node needs **A-R-N**: Agent, Role (`AmazonSSMManagedInstanceCore` or DHMC), Network (443 to `ssm`, `ssmmessages`, `ec2messages`).
- Session Manager = no SSH, no bastion, no inbound rules; logs to CWL/S3; port forwarding.
- Run Command: target by tag, `--max-concurrency`, `--max-errors`.
- Patch Manager: baseline → patch group tag → maintenance window → `AWS-RunPatchBaseline` Scan/Install.
- Parameter Store: standard free (4 KB, 10k), advanced $0.05 (8 KB, 100k, policies). SecureString = KMS.
- Automation $0.002/step, no free tier since 2026. Free on EC2: sessions, Run Command, patching, State Manager, Inventory.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [11.2.2 CloudTrail](../02-cloudtrail/notes.md): the society's gate register that records who did what.
