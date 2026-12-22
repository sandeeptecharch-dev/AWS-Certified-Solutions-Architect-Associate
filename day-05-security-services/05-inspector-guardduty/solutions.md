# 11.5 Inspector & GuardDuty: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: Inspector

### Part A

1. **CVE-2021-44228 (Log4Shell) on `order-export-1`.** All four conditions are true: Critical, exploit known, fix exists (2.15.0 closes this CVE; go to the newest version, because later CVEs were found), and the server is running. `checkout-api:v412` comes right after it, for the same reasons.
2. **Nobody runs it** (`inUseCount` is 0) and no exploit is listed. An attacker cannot attack software that is not running. Do not patch it: **delete the image**, and add an ECR lifecycle policy so old test images disappear by themselves.
3. **Same hole, different place.** `prod/checkout-api:v412` runs in 24 tasks; `dev/checkout-api:pr-1207` runs nowhere. The CVE tells you how bad the lock is. The place tells you how urgent it is.

### Part B

- **Why did Inspector find it without running the function?** It reads the package metadata in the deployment package (the `*.dist-info` folders). The code is never executed.
- **Why did the findings close?** A code update triggers a new scan. The old versions are gone, so Inspector sets the findings to `CLOSED`. Closed findings are deleted after 30 days.
- **Why does the image keep its findings?** An image never changes after the push. Fixing it means building a **new** image from a current base and deploying that one.
- **No findings at all?** Check the coverage lines at the top of the output. `ACTIVE` means scanned. If Inspector was already on before the lab, your registry rules may not include the lab repository.

---

## 🟡 Lab 2: GuardDuty

### Part A

1. **The mining finding:** isolate `order-export-1` and snapshot its disk. **The credential finding:** revoke the sessions of the role `shopfast-order-export`. They belong to the same incident: a stolen server and the key that was on it.
2. **An attempt is not a break-in.** Low means someone is knocking. Every public port 22 sees this all day. It is **High** when *your* instance is the one attacking others, because then it is already compromised. Fix the cause anyway: close port 22 and use Session Manager.
3. **`Stealth:IAMUser/CloudTrailLoggingDisabled`:** its title starts with `[SAMPLE]` and the user is `GeneratedFindingUserName`. A **real** one would deserve attention even as Low: attackers switch off the camera first.

### Part B

| Sample finding | Severity | Email? |
|---|---|---|
| `AttackSequence:IAM/CompromisedCredentials` | Critical | ✅ |
| `CryptoCurrency:EC2/BitcoinTool.B!DNS` | High | ✅ |
| `InstanceCredentialExfiltration.OutsideAWS` | High | ✅ |
| `UnauthorizedAccess:EC2/SSHBruteForce` | Low | ❌ |
| `Stealth:IAMUser/CloudTrailLoggingDisabled` | Low | ❌ |

- **No email?** Check three things in this order: the subscription is *Confirmed*, the rule's `Invocations` metric is above 0, the topic policy allows `events.amazonaws.com`.
- **Got more or fewer than 3?** Sample severities can change over time. Compare each one with the rule: 7 or higher sends an email.

---

## 🔴 Lab 3: The incident

### Step 2: first actions at 3 AM

- **Do:** cut the network, keep the disk, revoke the role's sessions, tell the team.
- **Do not:** terminate or reboot (you lose memory and maybe the disk), log in to "have a look" (you change the evidence, and the attacker may see you), or delete the finding.

### Step 4: why each action is there

| Action | Reason |
|---|---|
| Tag `SecurityStatus=quarantined` | Everybody sees it; nobody "repairs" the server by accident |
| Save the old security groups in a tag | You can undo a false alarm in one minute |
| Swap to a group with **no rules** | New connections stop, in and out |
| Snapshot | Evidence that survives the server |
| Stop | Security groups do **not** filter the VPC's DNS resolver. Without the stop, the lookups go on and the finding count keeps growing |

In a real case, capture the memory **before** you stop the server.

> 💡 **What the lab leaves out:** this instance has no IAM role. A real one does, and its stolen credentials work until they expire. Use the `AWSRevokeOlderSessions` policy from [the notes, section 6b](02-amazon-guardduty/notes.md#6b-aws-cli-).

### Step 7: a good incident report

> **What:** `order-export-1` was used to mine cryptocurrency, and its role credentials were used from outside AWS.
> **When:** 21 Dec, 3:07 AM. Server isolated 3:12, sessions revoked 3:21.
> **How:** Log4j 2.14.1 (CVE-2021-44228). Inspector had reported it on 1 December.
> **Done:** isolated, snapshot taken, sessions revoked, CloudTrail checked for the role's calls, server rebuilt with a current Log4j.
> **Change:** P1 findings now page an owner and must be closed in 48 hours. The build fails on critical findings. The role lost the permissions it did not need.

### 🏁 Challenge

The log shows one JSON line with `"action": "DRY_RUN_ISOLATE"` and the finding type as reason: the finding is real, the instance has `AutoIsolate=true`, and its VPC is on the list. Remove the tag and the action becomes `SKIP` with the reason "page a human". That is the design: automation acts only where the team agreed to it **before** the incident.
