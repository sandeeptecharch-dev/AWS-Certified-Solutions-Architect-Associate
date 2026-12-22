# 11.6 Security Hub & Detective: Lab solutions

| | |
|---|---|
| **Level** | Easy → Real-world |
| **Prerequisites** | Try [labs.md](labs.md) first |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Check your answers and understand *why* each one is right |

---

## 🟢 Lab 1: Which server first?

1. **8 findings on 6 resources.** A finding can name more than one resource. The credentials finding names both the role and the instance, so it appears twice.
2. The **image-resizer instance** (`i-0a1b2c3d4e5f60001`). It has all three kinds:

| Kind | Source | Finding |
|---|---|---|
| **Threat** (it is happening) | GuardDuty | Role credentials used from an external IP |
| **Vulnerability** (a way in) | Inspector | Remote code execution in the image library |
| **Misconfiguration** (the door is open) | Config, CSPM | IMDSv1 allowed; port 8080 open to the internet |

3. `orders-api` has one weakness and **no threat**. It is in a private subnet, no exploit is known, and a fix exists. Plan it for the next patch window.

**The lesson:** severity alone puts both HIGH findings side by side. Grouping by resource shows the attack. The paid Essentials plan does this at scale with **exposure findings**. Our script is a small, simplified version with its own scoring.

5. Setting **Notified** tells teammates that someone owns the finding. It also stops alert rules that only match `NEW`.

---

## 🟡 Lab 2: Automate the boring part

### Part A

1. **Severity = LOW** and the tag **Environment = dev**. With severity alone, you would also hide LOW findings in prod.
2. Security Hub sends an event for **every update**, not only for new findings. Match `Workflow.Status = NEW` too, and set the finding to `NOTIFIED` once someone owns it.
3. **`Workflow.Status`**. The service that found the problem controls `RecordState`.

### Part B

4. After the second import:

| Finding | Before | After | Rule |
|---|---|---|---|
| OpenSSL on `orders-api` | HIGH, NEW | **CRITICAL**, NEW | raise-orders-api |
| Missing CostCenter tag (dev) | LOW, NEW | LOW, **SUPPRESSED** | suppress-dev |
| No lifecycle on dev bucket | LOW, NEW | LOW, **SUPPRESSED** | suppress-dev |

Automation rules work on findings that arrive or are updated **after** the rule is created. That is why you import again.

5. The path is: button → custom action → EventBridge rule → SNS → email. **No email?** Check that you confirmed the subscription, and look in spam.

---

## 🔴 Lab 3: What did the role do?

### Part A

1. **Someone used the credentials of `shopfast-image-resizer-role` from 198.51.100.23**, an address flagged by AWS threat intelligence, between 1:30 AM on 18 December and 2:00 AM on 19 December, India time (20:00 to 20:30 UTC the next day).
2. **Managed:** list the buckets (14 calls) and read the bucket policy (6 calls). **Failed:** create an IAM user (9 calls denied), because the role had no IAM permissions. Least privilege worked.
3. **No.** It proves they looked at the bucket's policy. To prove that files were read, you need **CloudTrail S3 data events** (`GetObject`), which are off by default ([11.2.2](../02-governance-ssm-cloudtrail-config/02-cloudtrail/notes.md)). If they were off, say "we can't rule it out" and treat the invoices as exposed.
4. In this order:
   1. **Contain:** revoke the role's active sessions, so the stolen credentials stop working.
   2. **Isolate** the instance with a no-traffic security group. Otherwise the attacker can steal fresh credentials. Take a snapshot. Don't terminate it.
   3. **Check impact:** S3 data events, and other findings in the same finding group.
5. **IMDSv1.** The metadata service hands out role credentials to a simple web request, so a bug in the app can leak them. **IMDSv2** asks for a session token first, which stops most of these attacks.

**Sample incident summary:**

> At about 1:40 AM IST on Saturday, credentials of the image-resizer role were used from 198.51.100.23, a known bad address.
> They listed our buckets and read the invoices bucket policy. Attempts to create an IAM user failed.
> We revoked the sessions at 2:05 AM and isolated the server.
> We are checking whether any invoice was downloaded.
> Next: patch the image library, require IMDSv2, close port 8080.

### Part B

6. "No indicators" on a new graph means **very little**. Detective needs about **2 weeks** to learn what is normal, and it can't see activity from before you turned it on.
7. Your own number. Decide **before** the trial ends.

### Part C

8. The script shows **Detective $500.00**, CSPM $40.00 (AWS Config extra) and Essentials $166.28 a month. Most teams would say **no**: $500 a month is more than ten times the CSPM bill, for an account with no customer data. Keep GuardDuty and CSPM on in staging. Say **yes** if staging holds copies of real customer data. A better fix is to remove that data.
