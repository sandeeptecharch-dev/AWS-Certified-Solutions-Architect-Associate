# Lab 2: The guard at the car door (security groups)

> **City analogy:** A security group is a **guard with a guest list**. Anyone not on the list is ignored, silently. Guests let in can always walk back out (**stateful**). And the best guest lists don't name people by address, they say **"anyone wearing a `city-app` badge"** (security group references).

**Time:** 25 minutes · **Cost:** a second `t3.micro` for about 15 minutes (free tier eligible) · **Where:** EC2 console + CloudShell

You need the web server from Lab 1 (`city-web-1`, security group `city-web-sg`) running.

> These steps and scripts were written against the AWS documentation but **not run against a real account**.

## Part A: Timeout vs refused

### Step 1: Remove the HTTP rule
1. **EC2** → **Security Groups** → `city-web-sg` → **Inbound rules** → **Edit inbound rules**.
2. **Delete** the HTTP port 80 rule → **Save rules**.
3. Reload `http://<public-ip>`. The browser **spins and then times out**.

> **Timeout = the guard ignored you.** Security groups drop traffic silently. Changes apply **immediately**, no reboot.

4. Put the HTTP rule back (port 80, source `0.0.0.0/0`) and reload: the page is back at once.

### Step 2: Make the app refuse
1. Connect with **EC2 Instance Connect**.
2. Stop Apache and test from the instance itself and from CloudShell:

```bash
sudo systemctl stop httpd
curl -sS http://localhost          # curl: (7) Failed to connect ... Connection refused
```

From **CloudShell**:

```bash
curl -sS -m 5 http://<public-ip>   # Connection refused (fast!)
```

> **Refused = you reached the car, but nobody is inside.** The security group let you in; no app listens on port 80.

3. `sudo systemctl start httpd` to bring it back.

| You see | Meaning | Fix |
|---|---|---|
| **Timed out** (slow) | Security group, NACL or route blocks it | Check the inbound rule and the source |
| **Connection refused** (fast) | Reached the instance, no app on that port | Start or fix the app |

## Part B: Stateful, no outbound rule needed

### Step 3: Look at the outbound rules
`city-web-sg` → **Outbound rules**: one rule, **All traffic to 0.0.0.0/0**. That is the default.

Delete it (**Edit outbound rules** → **Delete** → **Save**). Now:
- Reload the website: **it still works**. The reply to an allowed inbound request goes out automatically: the SG is **stateful**.
- In Instance Connect, run `curl -sS -m 5 https://aws.amazon.com`: it **times out**. A *new* outbound connection needs an outbound rule.

Put the outbound rule back (**All traffic**, `0.0.0.0/0`).

## Part C: Tighten SSH

### Step 4: Replace "SSH from anywhere"
Lab 1 opened port 22 to `0.0.0.0/0`. Bots scan for that within minutes. Edit the SSH rule:
- **Source type: Custom** → start typing `com.amazonaws.` and pick the prefix list **`com.amazonaws.<region>.ec2-instance-connect`**.

EC2 Instance Connect still works (only the AWS service can reach port 22). Your laptop can't SSH in any more, which is the point. In production, prefer **Session Manager**: **no port 22 at all**.

## Part D: Reference a security group, not an IP

Goal: a second server (`city-app`) may **ping** the web server on its **private** IP, and nothing else may. We use ping (ICMP) because no other group allows it, so the result is easy to see.

### Step 5: Create the app badge and server
In **CloudShell**:

```bash
VPC=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query "Vpcs[0].VpcId" --output text)
APP_SG=$(aws ec2 create-security-group --group-name city-app-sg \
  --description "Day 3 app tier badge" --vpc-id $VPC \
  --tag-specifications 'ResourceType=security-group,Tags=[{Key=Project,Value=day03-city}]' \
  --query GroupId --output text)
echo $APP_SG
```

Launch the app server with **no** user data, wearing **both** `city-app-sg` (the badge) and `city-web-sg` (only so Instance Connect works):

```bash
WEB_SG=$(aws ec2 describe-security-groups --filters Name=group-name,Values=city-web-sg --query "SecurityGroups[0].GroupId" --output text)
AMI=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 --query Parameter.Value --output text)
aws ec2 run-instances --image-id $AMI --instance-type t3.micro \
  --security-group-ids $APP_SG $WEB_SG --associate-public-ip-address \
  --metadata-options HttpTokens=required \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=city-app},{Key=Project,Value=day03-city}]' \
  --query "Instances[0].InstanceId" --output text
```

### Step 6: Make a database-style guard
Create a third group `city-db-sg` that allows **ping only from anyone wearing `city-app-sg`**, and attach it to `city-web-1`:

1. **Security Groups** → **Create security group** → name `city-db-sg`, default VPC, tag `Project` = `day03-city`.
2. Inbound rule: Type **All ICMP - IPv4**, Source **Custom** → pick **`city-app-sg`** (type `sg-` to search). **Create security group**.
3. `city-web-1` → **Actions** → **Security** → **Change security groups** → add `city-db-sg` → **Save**.

### Step 7: Test the badge
Copy the **private IP** of `city-web-1`. Connect to `city-app` with Instance Connect:

```bash
ping -c 3 <web-private-ip>      # replies: city-app wears the city-app-sg badge
```

Now take the badge away: `city-app` → **Actions** → **Security** → **Change security groups** → remove `city-app-sg` (keep `city-web-sg`) → **Save**. Run the same ping again: **no replies** (timeout). Put the badge back: replies return, with no change to `city-db-sg` at all.

From **CloudShell**, `ping -c 3 <web-public-ip>` also gets no reply: CloudShell does not wear the badge.

> Lesson: the rule says **"anyone wearing `city-app-sg`"**, not an IP address. Add 10 more app servers with Auto Scaling and they all get in automatically. This is exactly how a real **database SG** should look: port 3306 from **app-sg** only.

> Also notice: security groups **add up**. `city-web-1` wears `city-web-sg` (port 80 from everywhere) **and** `city-db-sg`. All rules from all groups apply. A strict group never cancels a wide-open one.

## Part E: Audit every guard

```bash
python3 scripts/sg_audit.py                  # current Region
python3 scripts/sg_audit.py --all-regions    # every Region (slower)
```

It lists every inbound rule open to `0.0.0.0/0` or `::/0`, marks admin and database ports as **HIGH**, ports 80/443 as **INFO**, and shows how many network interfaces use each group. If you finished Step 4, `city-web-sg` should show only **INFO** for port 80.

### Step 8: Clean up the extras
Terminate `city-app` (keep `city-web-1` for Lab 4). The security groups are deleted by `scripts/cleanup.sh` at the end of Lab 4.

## Reflect
- Why is "allow from `app-sg`" better than "allow from 10.0.1.25"?
- You need to **block one bad IP address**. Can a security group do it? (No: allow-only. Use a **network ACL**, in the VPC section.)
- Three SGs on one instance: which rules apply? (All of them, added together.)

---

**Day 3 reading path:** ← [Step 2: Lab 1](lab-01-launch-web-server.md) · [Overview](README.md) · [Step 4: Lab 3](lab-03-types-and-pricing.md) →
