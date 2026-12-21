# 11.2 SSM, CloudTrail & Config: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: Systems Manager

### Part A

1. **A-R-N:**

| Need | Fails when… |
|---|---|
| **A**gent | Custom AMI without the SSM Agent, or the agent was stopped/uninstalled |
| **R**ole | No instance profile with `AmazonSSMManagedInstanceCore`, and DHMC is off (or the instance allows IMDSv1, which DHMC ignores) |
| **N**etwork | No outbound 443 to the SSM endpoints: private subnet without NAT or endpoints, an SG/NACL blocking 443, or endpoint private DNS off |

2. **`com.amazonaws.ap-south-1.ssm`**, **`…ssmmessages`** (Session Manager channel) and **`…ec2messages`** (Run Command), all interface endpoints with **private DNS** on, and an endpoint SG allowing 443 from the VPC. Add an S3 **gateway** endpoint if patching needs the Amazon Linux repos (they are served from S3).
3. The **agent calls out** over HTTPS and keeps a channel open to Systems Manager. Your session travels down that existing outbound channel. Security groups are stateful, so the replies are allowed. No inbound rule is ever needed.

### Part B

- **Step 2:** `curl` to the metadata service without a token returns **401 Unauthorized**, because the instance requires **IMDSv2** (token first: `TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")`). That's the protection against SSRF attacks stealing role credentials.
- **Step 3:** no transcript. Session history shows *that* you connected (and CloudTrail has the `StartSession` event), but not *what* you typed. Turn on session logging to CloudWatch Logs/S3 in the **preferences** (`SSM-SessionManagerRunShell` document); the Terraform in `01-systems-manager/code/terraform` does this, KMS-encrypted.
- **Step 4:** without `--with-decryption` the `Value` is the **ciphertext** (base64); with it, the plaintext. Decryption needs `kms:Decrypt` on the key (here the AWS managed `aws/ssm` key). In production, use a customer managed key and allow decrypt only `kms:ViaService = ssm.ap-south-1.amazonaws.com`.
- **Step 5:** one instance matched the tag, so 50 % rounds up to 1 at a time. With 200 servers, `--max-concurrency 50%` means 100 at once: too many for a restart. ShopFast uses 10 % for restarts, 25 % for patching.
- **Step 6** (`sample-fleet.json`):

| Server | Verdict | Fix |
|---|---|---|
| `legacy-invoice-worker` | UNMANAGED: no profile, IMDSv1, private | Attach the instance profile (or turn on DHMC) **and** require IMDSv2; make sure the subnet has SSM endpoints |
| `bastion-old` | STALE: ConnectionLost | It's a bastion we don't need any more: **terminate it**. If it were needed: check the agent service and its network path |
| `orders-api-2` | UNPATCHED: 4 missing | Check why it missed Sunday's window (`Patch Group` tag?), then `AWS-RunPatchBaseline Install` in the next window |
| `search-indexer` | OK, old agent | State Manager `AWS-UpdateSSMAgent` association (weekly) |

---

## 🟡 Lab 2: CloudTrail

### Part A

1. **Management events** (control plane, on in event history by default), **data events** (S3 objects, Lambda invokes, DynamoDB items…, off by default) and **network activity events** (calls through VPC endpoints, off by default). **Insights events** are a fourth, optional, analysed type.
2. IAM is a **global service**: its events are logged in **us-east-1**. Search event history there (`--region us-east-1`), or use a multi-Region trail, which includes global events.
3. That every log file delivered in the period is **unchanged, not deleted, and nothing was added**. CloudTrail writes a **signed digest file every hour** containing the hashes of the log files (and of the previous digest, forming a chain).

### Part B

- **Step 1:** `aws:SourceArn` = this trail's ARN stops the **confused deputy** problem: without it, *any* account's CloudTrail (the service principal is shared) could write into your bucket if it knew the name.
- **Step 2:** `userIdentity` shows your SSO role session (`AssumedRole`, session name = your user), `sourceIPAddress` = your public IP, `userAgent` = `aws-cli/2.x …`. If you'd done it in the console, the user agent shows the console and the IP may show `AWS Internal` for some calls.
- **Step 3:** you'll see the lab's own calls: `CreateTrail`, `StartLogging`, `PutBucketPolicy`, `AuthorizeSecurityGroupIngress`, the `RunInstances` from Lab 1… This is how you scope an incident: **"what else did this identity touch?"**
- **Step 4** (sample timeline):

```
20:41Z  vendor-payments-dev logs in to the console WITHOUT MFA from 103.21.58.77
20:43Z  opens TCP 22 to 0.0.0.0/0 on sg-0payments0123456
20:44Z  tries to stop AWS Config      → DENIED by SCP
20:45Z  tries to stop CloudTrail      → DENIED by SCP
20:46Z  Config remediation (SSM Automation) revokes the rule: exposure ~3 minutes
20:52Z  creates a new access key for itself (persistence attempt)
03:12Z  responder (SSO) deactivates the key; vendor user to be deleted, MFA enforced for all humans
```

- **Step 5:** files are under `AWSLogs/<account>/CloudTrail/<region>/YYYY/MM/DD/`. Note that the multi-Region trail writes folders for **every Region**, even ones you never use, and `us-east-1` holds the IAM/STS events.
- **Step 6:** first run: `… digest files valid`, `… log files valid`. After editing a file: **`Log file s3://…json.gz INVALID: hash value doesn't match`**. With versioning, the original version is still in the bucket: in production you'd also have Object Lock, a no-delete bucket policy and a separate log archive account so the attacker can't even try.

---

## 🔴 Lab 3: AWS Config

### Part A

1. **CloudTrail.** In the Config console, the SG's **Resource timeline** shows each configuration change with the **CloudTrail events** that caused it; click through to the event (`userIdentity`, `sourceIPAddress`). From the CLI: `aws cloudtrail lookup-events --lookup-attributes AttributeKey=ResourceName,AttributeValue=<sg-id>`.
2. **Detective** (it finds and can fix after the change). Preventive controls for "no SSH from the internet": an **SCP** denying `ec2:AuthorizeSecurityGroupIngress` when the CIDR is `0.0.0.0/0` on port 22 is hard to express, so in practice: **IAM permissions** (only the network pipeline may change SGs), **AWS Firewall Manager** security group policies, and **CloudFormation Hooks / Guard** in CI. Config remains the safety net.
3. **Cost:** every configuration item costs $0.003; recording everything in a lab is a waste. **IAM types** are global: recording them in each Region you enable gives identical CIs N times.

### Part B

- **Step 1:** only **one customer-managed recorder** per account per Region. If Control Tower set one up, reuse it; it must record `AWS::EC2::SecurityGroup` (Control Tower records all types by default).
- **Step 2:** **NON_COMPLIANT** for `restricted-ssh` (0.0.0.0/0 on 22). For `required-tags` the SG is **COMPLIANT**: `ssm-lab.sh` tagged it `Project` and `Environment`. The **Config bucket** and **trail bucket** have `Project` but no `Environment` tag → **NON_COMPLIANT** on required-tags: a nice reminder that tag rules catch your own scripts too.
- **Step 3:** `describe-remediation-execution-status` → `State: SUCCEEDED`, steps from `AWS-DisableIncomingSSHOnPort22`. `describe-security-groups` → `IpPermissions: []`.
- **Step 4:** after re-evaluation: **COMPLIANT**. Without the manual trigger, change-triggered rules re-evaluate on the next configuration item (the remediation itself creates one).
- **Step 5:** timeline order: CI after `AuthorizeSecurityGroupIngress` → compliance **NON_COMPLIANT** → CI after `RevokeSecurityGroupIngress` → **COMPLIANT**. Some CIs list `relatedEvents` (CloudTrail event IDs); if empty, search CloudTrail by resource name and time.
- **Step 6:** `RevokeSecurityGroupIngress` was made by the **remediation role** (`shopfast-lab112-config-remediation`), with the call coming from SSM Automation (`invokedBy`/`sourceIPAddress` = `ssm.amazonaws.com`). Your audit evidence now has a human change and an automated fix, both attributed.
- **Step 7:** typically **2–6 minutes**: recorder captures the change (~1–3 min) → rule evaluates → remediation starts → SG fixed. That is detective speed. For second-level reaction, add an EventBridge rule on the CloudTrail `AuthorizeSecurityGroupIngress` event that triggers the same runbook.
- **Step 8:**

```
--changes-per-day 4000   → CIs 120,000 × $0.003 = $360 + evaluations ≈ $485  → ≈ $845/month
--changes-per-day 120000 → CIs 3.6 M  × $0.003 = $10,800 + evaluations ≈ $5,705 → ≈ $16,505/month
```

Fix for the ENI storm: **exclude** `AWS::EC2::NetworkInterface` (`EXCLUSION_BY_RESOURCE_TYPES`) in non-prod, use a **daily** override for it in prod, keep **continuous** for security-relevant types (SG, IAM, S3, RDS, KMS, CloudTrail), record **global types in one Region**, and remove duplicate rules (Security Hub + conformance pack checking the same thing).
