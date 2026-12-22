# Lab 1: Rent your first car (launch a web server with user data)

> **City analogy:** You walk into the rental garage, pick a **hatchback** (`t3.micro`), choose the **factory build** (Amazon Linux 2023 AMI), post a **guard** at the door (security group), and leave the **valet a checklist** (user data) that installs a web server before you arrive.

**Time:** 30 minutes · **Cost:** free tier eligible (`t3.micro`), otherwise about 1 US cent per hour plus a small public IPv4 charge. Terminate at the end · **Where:** AWS Console + CloudShell, signed in as your admin user (not root)

> These steps and scripts were written against the AWS documentation but **not run against a real account**. If a console label has moved, look for the same words nearby.

## Part A: Launch in the console

### Step 1: Open the launch wizard
1. Pick a Region in the top right (for example **N. Virginia us-east-1** or the one closest to you). Instances live in **one Region and one AZ**.
2. **EC2** → **Instances** → **Launch instances**.

### Step 2: The 7 choices
| Wizard section | Choose | Why |
|---|---|---|
| **Name and tags** | `city-web-1`, and add tag `Project` = `day03-city` | The tag lets `cleanup.sh` find it |
| **Application and OS Images (AMI)** | **Amazon Linux 2023 AMI**, 64-bit (x86) | AWS-provided, free, uses `dnf` |
| **Instance type** | **t3.micro** (look for **Free tier eligible**) | Small hatchback |
| **Key pair** | **Proceed without a key pair** | We will use EC2 Instance Connect in the browser. (Create one if you want to try SSH from your laptop) |
| **Network settings** → Edit | Default VPC, any subnet, **Auto-assign public IP: Enable** | So the internet can reach it |
| | **Create security group** named `city-web-sg` | The guard |
| | Rule 1: **SSH, port 22**, source **Anywhere 0.0.0.0/0** *(for today only, we tighten it in Lab 2)* | For Instance Connect |
| | **Add rule** → **HTTP, port 80**, source **Anywhere** | For the website |
| **Configure storage** | Keep 8 GiB **gp3** | The boot |
| **Advanced details** → **User data** | Paste the whole file [`user-data/web-server-al2023.sh`](user-data/web-server-al2023.sh) | The valet checklist |

Also in **Advanced details**: check **Metadata version** = **V2 only (token required)**. That is IMDSv2.

3. Look at the **Summary** panel on the right, then **Launch instance** → **View all instances**.

### Step 3: Watch it start
- State goes `pending` → `running`. **Status checks** go from "Initializing" to **"3/3 checks passed"** in a minute or two.
- Select the instance and read the **Details** tab: Instance ID, **Public IPv4 address**, **Private IPv4 address**, **Availability Zone**, AMI ID.

### Step 4: Open the website
Copy the **Public IPv4 address** and open `http://<public-ip>` in a browser.

> Use **http://**, not https. Some browsers force https and you will see nothing: there is no port 443 rule and no certificate.

You should see a dark page "Hello from the AWS City car rental garage" with your instance ID, type and AZ. If not, wait a minute: the valet is still running `dnf install`.

## Part B: Look inside the car

### Step 5: Connect with EC2 Instance Connect
1. Select the instance → **Connect** → tab **EC2 Instance Connect** → username `ec2-user` → **Connect**.
2. A terminal opens in the browser. Run:

```bash
whoami                                            # ec2-user
sudo tail -n 20 /var/log/cloud-init-output.log    # the valet's report: your user data output
systemctl status httpd --no-pager                 # Apache is running
```

### Step 6: Ask the instance about itself (IMDSv2)

```bash
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/ ; echo
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/public-ipv4 ; echo
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/user-data | head -5
```

Now try **without** the token:

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://169.254.169.254/latest/meta-data/
```

You get **401**. IMDSv2 only answers callers who first got a session token.

> Notice: `user-data` is readable from inside the instance (and by anyone with `ec2:DescribeInstanceAttribute`). That is why **secrets never go in user data**.

## Part C: Park and return the car

### Step 7: Stop and start (what changes?)
1. Write down the **public IP** and **private IP**.
2. **Instance state** → **Stop instance**. Wait for `stopped`.
   - Compute billing stops. The 8 GiB EBS volume is still billed (you still pay for parking).
3. **Instance state** → **Start instance**. Wait for `running`.
4. Compare:

| | Before | After stop/start |
|---|---|---|
| Private IP | | **same** |
| Public IP | | **different** |
| Instance ID | | **same** |

5. Open the new public IP. The page shows the **old "Page written at" time**: **user data did not run again**. It only runs on the first boot.

### Step 8: Try the same launch from the CLI (optional)
Open **CloudShell**, upload this `day-03-ec2` folder (or `git clone` your repo), then:

```bash
cd day-03-ec2/scripts
bash launch-web-server.sh
```

It finds the latest AL2023 AMI from the SSM public parameter, reuses or creates `city-web-sg` (port 80 from anywhere, port 22 **only from the EC2 Instance Connect service prefix list**), launches `city-web-1`, waits, and prints the URL and how many seconds it took for the page to come up. **Note the seconds**: you will compare it with the golden AMI in Lab 4.

> Keep **one** web instance running for Labs 2 and 4. Terminate any extras.

## Reflect
- Which of the 7 launch choices decides the price? (Mostly instance type, plus purchasing option, storage and public IP.)
- Why does the public IP change on stop/start, and what would you use if it must not? (Elastic IP, section 4.)
- Your user data installed packages on every new server. What if you launch 50 servers at 9 a.m.? (Lab 4 answers this.)

---

**Day 3 reading path:** ← [Step 1: Theory notes](../../sections/03-ec2.md) · [Overview](README.md) · [Step 3: Lab 2](lab-02-security-groups.md) →
