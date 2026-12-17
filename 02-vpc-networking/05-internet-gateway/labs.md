# 2.5 Internet Gateway: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [notes.md](notes.md) read; AWS CLI v2 signed in with `aws configure sso`; Terraform ≥ 1.10 for Lab 3 |
| **Estimated cost** | Labs 1–2: **free**. Lab 3: 💰 ~$0.02 for one hour (t3.micro ~$0.0112/hour + public IPv4 $0.005/hour; t3.micro may be covered by your free tier) |
| **Region** | `ap-south-1` (Mumbai) |

**🎓 Outcomes:** troubleshoot with the 4 keys, build an IGW with the CLI, and reproduce the launch-day incident.

> ⚠️ **Cost warning.** The IGW is free. The **EC2 instance and its public IP in Lab 3 are billed by the hour.** Run every 🧹 Cleanup the same day.

---

## 🟢 Lab 1 (Easy): Which key is missing? (paper exercise)

**Goal:** practise the 4-key checklist: IGW attached · route to IGW · public IP · SG/NACL allow.

For each ticket, name the missing key and the fix:

1. "IGW `igw-0aa` shows state **detached**."
2. "My EC2 in `app-a` has a public IP, the SG allows 443, but it times out." (`rt-app-a` has `0.0.0.0/0 → nat-a`.)
3. "New landing page server, public subnet, route to IGW, SG allows 80. Public IPv4 column is empty."
4. "Everything looks fine, but the SG only allows port 22 from the office. The site uses port 443."

### ✅ Expected result

Four answers with one key each. Check in [solutions.md](solutions.md).

### 🧹 Cleanup

Nothing to clean. 🙂

---

## 🟡 Lab 2 (Medium): Create, attach and route an IGW with the CLI

**Goal:** watch a subnet turn public in two commands.

### Steps

1. Run the script. It builds a VPC, one subnet and a route table, **without** an IGW (tagged `Project=shopfast-lab25`):
   ```bash
   cd code/cli && ./create-igw.sh
   ```
2. The script pauses and asks you to check the subnet type. In a second terminal:
   ```bash
   python3 ../../../04-route-tables/code/cli/route_audit.py --tag-project shopfast-lab25
   ```
3. Press Enter. The script creates the IGW, attaches it and adds the default route.
4. Run the audit again.
5. Try to delete the IGW while it is attached:
   ```bash
   aws ec2 delete-internet-gateway --internet-gateway-id <IGW_ID>
   ```

### ✅ Expected result

- Step 2: the subnet is **isolated**. Step 4: the subnet is **public** with `igw-…` as the default route.
- Step 5 fails with `DependencyViolation` (it is still attached).

### 🧹 Cleanup

```bash
./cleanup.sh   # detach + delete IGW, route table, subnet, VPC (tag Project=shopfast-lab25)
```

---

## 🔴 Lab 3 (Real-world): Reproduce the launch-day incident with Terraform 💰

**Goal:** a web server that "should" work but doesn't, then fix it with one variable.

### Steps

1. `cd code/terraform`, copy `terraform.tfvars.example` to `terraform.tfvars`. It sets `create_web_server = true` and `assign_public_ip = false`.
2. `terraform init -backend-config=backend.hcl && terraform apply`.
3. Read the outputs. Try `curl -m 5 http://<web_public_ip>`.
4. Run the 4-key check:
   ```bash
   python3 ../cli/internet_check.py --instance-id $(terraform output -raw web_instance_id)
   ```
5. Fix it without rebuilding the server: set `attach_elastic_ip = true` and run `terraform plan`. What will change?
6. `terraform apply`, then `curl -m 5 http://$(terraform output -raw web_public_ip)`.

### ✅ Expected result

- Step 3: `web_public_ip` is empty, so there is nothing to curl.
- Step 4: keys 1, 2 and 4 are ✅, key 3 (public IP) is ❌.
- Step 5: `Plan: 1 to add` (the Elastic IP). The instance itself is not changed.
- Step 6: `<h1>ShopFast Diwali Sale</h1>`.

### 🧹 Cleanup

```bash
terraform destroy   # stops the EC2 and public IP billing
```
