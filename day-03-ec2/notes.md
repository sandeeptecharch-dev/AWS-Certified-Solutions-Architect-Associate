# 3. Amazon EC2 (Elastic Compute Cloud)

> **City analogy:** EC2 is the city's **car rental garage**. You pick a **car model** (instance type), choose a **factory build** (AMI), get the **car key** (key pair), tell the **valet** what to set up before you arrive (user data), post a **guard** at the car door (security group) and choose **how you pay**: by the minute like a taxi, on a long lease, or a cheap standby car that can be called back (purchasing options).

Topics in this section:
- What EC2 is and what you manage
- Launching an instance: the 7 choices
- Instance types and how to read their names
- AMIs, golden AMIs, copying and sharing AMIs across accounts
- User data (bootstrap scripts)
- Connecting: SSH, EC2 Instance Connect, Session Manager
- Security groups and the ports to know
- Public and private IP addresses
- Instance lifecycle: stop, start, reboot, terminate
- Purchasing options: On-Demand, Savings Plans, Reserved, Spot, Dedicated, Capacity Reservations

---

## Part 1: What EC2 is

EC2 gives you **virtual servers** ("instances") in the AWS cloud. You choose the CPU, memory, disk, network and operating system, start it in minutes, and pay only while it runs.

- **Infrastructure as a Service (IaaS):** AWS looks after the building, the hardware and the virtualisation. **You** look after the operating system, patches, your software, your data and the firewall rules.
- **Regional service, zonal instance:** you pick a Region, and every instance lives in **one subnet in one Availability Zone**. For high availability you run instances in **two or more AZs** (load balancers and Auto Scaling come in a later section).
- **Billing:** most Linux and Windows instances are billed **per second** (60-second minimum) while in the `running` state.

> **Analogy:** The rental garage owns the cars and fixes the engines. You choose where to drive, what you carry in the boot and who you let in.

| Who looks after it? | AWS | You |
|---|---|---|
| Data centre, hardware, hypervisor | ✅ | |
| Guest operating system and patches | | ✅ |
| Applications and data | | ✅ |
| Security group rules | | ✅ |
| IAM role for the instance | | ✅ |

---

## Part 2: Launching an instance, the 7 choices

Every launch, in the console or the CLI, is the same set of choices.

| # | Choice | City analogy | Notes |
|---|---|---|---|
| 1 | **Name and tags** | Number plate and sticker | Tags (`Name`, `Env`, `Owner`) drive billing reports and automation |
| 2 | **AMI** | The **factory build** of the car | OS plus any pre-installed software. Regional |
| 3 | **Instance type** | The **car model** | CPU, memory, network. e.g. `t3.micro` |
| 4 | **Key pair** | The **car key** | AWS keeps the lock (public key), you keep the key (private key). Only for SSH/RDP |
| 5 | **Network and security group** | Which **street** to park on, and the **guard** at the door | VPC, subnet (= AZ), public IP on/off, security groups |
| 6 | **Storage** | The **boot** of the car | Root EBS volume (gp3 by default). More in section 4 |
| 7 | **Advanced: user data, IAM role** | **Valet checklist** and the car's own **parking pass** | Bootstrap script, instance profile, IMDSv2 |

> **Exam habit:** whenever an app on EC2 needs to call another AWS service, the answer is an **IAM role attached to the instance** (instance profile). Never put access keys on the instance.

---

## Part 3: Instance types

### How to read the name

```
   m  7  g  .  2xlarge
   │  │  │      │
   │  │  │      └── size: nano, micro, small, medium, large, xlarge, 2xlarge ... metal
   │  │  └───────── extra attributes: g = Graviton (ARM), i = Intel, a = AMD,
   │  │                                d = local NVMe disk, n = more network, e = extra
   │  └──────────── generation (newer = faster and usually cheaper per unit of work)
   └─────────────── family: what the car is built for
```

Each size step roughly **doubles** vCPU, memory and price: `large` (2 vCPU) → `xlarge` (4) → `2xlarge` (8).

### Families: pick the car for the job

| Family | Built for | City analogy | Example workloads |
|---|---|---|---|
| **T** (t3, t4g) | Burstable general purpose | Everyday **hatchback**: cheap, sprints when needed | Small websites, dev/test, low-traffic apps |
| **M** (m7i, m7g) | General purpose, balanced | Family **saloon** | App servers, small databases, mixed workloads |
| **C** (c7i, c7g) | **Compute** optimised | **Sports car**: big engine | Batch processing, media encoding, gaming servers, HPC, scientific models |
| **R, X, z** (r7g, x2iedn) | **Memory** optimised | **Removal truck**: huge load space | In-memory caches, large relational databases, real-time big data |
| **I, D, H** (i4i, d3) | **Storage** optimised, fast local disk | **Cargo van** with racks | NoSQL (Cassandra, MongoDB), data warehousing, OLTP with high disk IOPS |
| **P, G, Inf, Trn** | **Accelerated** (GPU or AWS chips) | **Race car** with a turbo | Machine learning training/inference, graphics |

**Hook: "T-M-C-R-I-G"** → **T**iny bursts, **M**ain/middle, **C**ompute, **R**AM, **I**/O (storage), **G**raphics.

### Burstable (T) instances and CPU credits
- A T instance has a **baseline** CPU (for example 10% to 20%) and **earns credits** while it is below baseline. It **spends** credits to burst above it.
- If credits run out in **standard** mode, CPU drops to the baseline. In **unlimited** mode (the default for T3/T4g) it keeps bursting and you pay a small extra charge.
- Good for spiky, mostly idle work. Bad for steady 100% CPU: use M or C instead.

> **Analogy:** a hatchback that saves fuel while cruising and spends it to overtake.

### Graviton (the `g` letter)
AWS-designed ARM processors. Usually around **20% to 40% better price-performance** for Linux workloads that can run on ARM (most modern runtimes can). Not for Windows, and some older software only runs on x86.

### Free tier note
Accounts created **on or after 15 July 2025** get AWS **Free Tier credits** (and a 6-month free plan) instead of the old 750-hours-per-month offer. The launch wizard marks eligible types with **"Free tier eligible"** (for example `t3.micro`, `t3.small`, `t4g.micro`, `t4g.small`). Always check the label in your own account.

---

## Part 4: AMIs (Amazon Machine Images)

An **AMI** is the template you launch from: an OS, settings, and any software you baked in, plus snapshots of the volumes and the default block-device mapping.

> **Analogy:** the **factory build** of a car. Two cars from the same build come out identical: same seats, same radio presets, same software.

### Where AMIs come from

| Source | Example | Notes |
|---|---|---|
| **AWS provided** | Amazon Linux 2023, Ubuntu, Windows Server | Patched regularly, free (except licences like Windows) |
| **AWS Marketplace** | Hardened OS, firewalls, vendor appliances | May add a per-hour software charge |
| **Community AMIs** | Public AMIs from anyone | Check the owner before you trust one |
| **Your own (custom)** | Your **golden AMI** | Created from a running or stopped instance |

### Key facts
- An AMI is **regional**. To use it in another Region, **copy** it (`copy-image`). The copy gets a **new AMI ID**.
- Creating an AMI takes **EBS snapshots** of the volumes. You pay for the snapshot storage until you **deregister the AMI and delete the snapshots**.
- By default AWS **reboots** the instance while creating the image, so the file system is consistent. "No reboot" is faster but riskier.
- Use the **SSM public parameter** to always get the latest Amazon Linux 2023 AMI in any Region:
  `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64`

### Golden AMI: bake vs bootstrap

A **golden AMI** is your company's approved, pre-configured image: OS patched, agents installed, hardening applied, your app runtime ready. Teams launch from it instead of building every server from scratch.

| | **Bake** (in the AMI) | **Bootstrap** (in user data at launch) |
|---|---|---|
| What | Slow, stable things: packages, agents, hardening, runtime | Fast, per-instance things: config, environment name, latest app version, secrets lookup |
| Boot time | ⚡ fast | 🐢 slower (installs on every launch) |
| Change | Needs a new AMI version | Just change the script |
| Analogy | Car leaves the factory with the roof rack fitted | Valet adjusts the seat and the radio when you arrive |

**Exam rule:** "instances take too long to start because they install software at boot" → **golden AMI** (bake it). Most real setups do **both**: a golden AMI plus a small user-data script.

Build golden AMIs by hand, or automate the pipeline (build, test, distribute to Regions and accounts) with **EC2 Image Builder**.

### Sharing AMIs across accounts

| Share with | How | Notes |
|---|---|---|
| **Specific accounts** | Add the account ID to **launch permissions** | Most common |
| **Organization or OU** | Add the **organization ARN** or **OU ARN** | Best for a multi-account company: new accounts get it automatically |
| **Public** | Make the AMI public | Rarely what you want. **Block public access for AMIs** is on by default for new accounts |

Rules to remember:
- Sharing does **not** move or copy the AMI. You stay the **owner**. The other account can launch from it, or **copy** it to own its own version.
- Sharing is **per Region**. Copy the AMI first, then share in each Region.
- **Encrypted AMIs:** you can only share them if they are encrypted with a **customer managed KMS key**, and the key policy must let the other account use that key. AMIs encrypted with the **AWS managed key** (`aws/ebs`) **cannot be shared**: copy them and re-encrypt with a customer managed key first.
- AMIs with **AWS Marketplace product codes** have restrictions; you cannot always share them freely.
- If you deregister the shared AMI, the other account can no longer launch from it (instances already running keep running).

> **Analogy:** you lend the **blueprint** to a partner garage. They can build cars from it, but it is still your blueprint. If it is in a locked safe (encrypted), you must also lend them the **safe key** (KMS key permission).

---

## Part 5: User data (bootstrap scripts)

**User data** is a script you pass at launch. **cloud-init** runs it **once, on the first boot only**, as **root**.

```bash
#!/bin/bash
dnf update -y
dnf install -y httpd
systemctl enable --now httpd
echo "<h1>Hello from $(hostname -f)</h1>" > /var/www/html/index.html
```

| Fact | Detail |
|---|---|
| When it runs | First boot only (by default). Stop/start does **not** run it again |
| Runs as | `root`, so no `sudo` needed |
| Size limit | 16 KB (raw, before base64) |
| Where to check | `/var/log/cloud-init-output.log` on the instance |
| Read it back | Instance metadata: `http://169.254.169.254/latest/user-data` |
| Secrets | **Never** put passwords in user data: anyone who can read the instance attributes can read it. Use Secrets Manager or Parameter Store with an IAM role |

> **Analogy:** a checklist you leave for the **valet**: "fill the tank, set the radio, put the child seat in". The valet does it once, before your first drive.

**Instance metadata service (IMDS)** at `169.254.169.254` lets the instance learn about itself (ID, AZ, type, role credentials). Use **IMDSv2** (session token required). It protects against SSRF attacks. More in section 4.

---

## Part 6: Connecting to your instance

| Method | Needs | Open port? | Best for |
|---|---|---|---|
| **SSH** (Linux/Mac/Windows 10+) | Key pair `.pem`, public IP or route | **22** inbound | Classic method |
| **PuTTY** (older Windows) | Key pair `.ppk` | **22** inbound | Windows without OpenSSH |
| **EC2 Instance Connect** | Browser, Amazon Linux or Ubuntu with the agent | **22** from the AWS service range (or an **Instance Connect Endpoint** for private subnets) | Quick browser access; pushes a one-time key for 60 seconds |
| **Session Manager** (Systems Manager) | SSM Agent + IAM role on the instance | **None** | Production: no keys, no open ports, every session logged |
| **RDP** (Windows) | Key pair to decrypt the admin password | **3389** inbound | Windows desktops |

```bash
chmod 400 my-key.pem                       # SSH refuses keys that others can read
ssh -i my-key.pem ec2-user@<public-ip>     # Amazon Linux user is ec2-user, Ubuntu is ubuntu
```

**Key pairs:** RSA or ED25519. AWS stores only the **public** key. If you lose the private key, you cannot download it again (you can still get in with Session Manager or Instance Connect, or by swapping the volume).

---

## Part 7: Security groups

A **security group (SG)** is a virtual firewall attached to an instance's network interface.

> **Analogy:** the **guard at the car door** holding a guest list. Anyone not on the list is turned away silently. And if you invited someone in, the guard always lets them walk back out (stateful).

| Rule | Meaning |
|---|---|
| **Allow rules only** | You cannot write a Deny rule (use a network ACL for that) |
| **Default inbound** | Everything **denied** |
| **Default outbound** | Everything **allowed** |
| **Stateful** | If a request is allowed in, the reply goes out automatically (and the other way) |
| **Source** | An IP range (CIDR), **another security group**, or a prefix list |
| **Many to many** | An instance can have several SGs, one SG can be on many instances |
| **Scope** | Belongs to **one VPC** in **one Region** |
| **Changes** | Apply **immediately**, no restart |

### Referencing a security group (exam favourite)
Instead of IP addresses, say: "allow port 3306 **from the `web-sg` security group**". Every instance wearing `web-sg` can reach the database, even when IPs change or Auto Scaling adds new servers.

```
Internet ──80/443──► [ web-sg ] EC2 web ──3306 (source: web-sg)──► [ db-sg ] Database
```

### Ports to know

| Port | Protocol | Used for |
|---|---|---|
| **22** | SSH | Log in to Linux; also **SFTP** |
| **21** | FTP | File transfer (old, unencrypted) |
| **80** | HTTP | Unencrypted websites |
| **443** | HTTPS | Encrypted websites |
| **3389** | RDP | Log in to Windows |
| 3306 / 5432 / 1433 / 1521 | MySQL / PostgreSQL / SQL Server / Oracle | Databases (comes back in the database section) |

### Debugging clue
- **Connection timed out** → a **security group** (or NACL/route) is blocking you. The guard ignored you.
- **Connection refused** → you reached the instance, but **no app is listening** on that port (e.g. `httpd` is not running).

---

## Part 8: IP addresses (the short version)

| Type | Changes? | Notes |
|---|---|---|
| **Private IP** | No (fixed for the life of the instance) | Used inside the VPC |
| **Public IP** (auto-assigned) | **Yes**, every **stop/start** | Lets the internet reach you. AWS charges per hour for every public IPv4 address |
| **Elastic IP** | No, until you release it | A fixed public IP you own. Details in section 4 |

> **Analogy:** a private IP is your house number inside the gated estate. The public IP is a temporary visitor parking spot that changes every time you leave and come back.

---

## Part 9: Instance lifecycle

```
pending ──► running ──► stopping ──► stopped ──► (start) ──► pending
               │                         │
               └────── shutting-down ──► terminated (gone for good)
```

| Action | What happens | You pay for | City analogy |
|---|---|---|---|
| **Reboot** | OS restart, same host, same public IP | Running | Turn the key off and on |
| **Stop** (EBS-backed only) | Shut down. RAM lost. Usually moves host. **Public IP changes**. Instance store data lost | **EBS storage only**, not compute | Park the car in the garage: no driving fee, still pay for parking |
| **Terminate** | Instance deleted. Root EBS volume deleted by default (`DeleteOnTermination = true`) | Nothing after it ends | Return the car to the rental desk |
| **Hibernate** | RAM saved to the EBS root volume | EBS storage | Section 4 |

- **Termination protection** (`DisableApiTermination`) stops accidental terminate from the console/API. It does **not** stop an OS shutdown that is set to terminate.
- Extra EBS volumes attached later default to `DeleteOnTermination = false`, so they survive.

---

## Part 10: Purchasing options

| Option | City analogy | Discount vs On-Demand | Commitment | Best for |
|---|---|---|---|---|
| **On-Demand** | **Taxi**: pay per second | None | None | Short, unpredictable, can't be interrupted; testing |
| **Savings Plans** | **Monthly spend pledge**: "I'll spend $10/hour on cars" | Up to 72% | $/hour for 1 or 3 years | Steady usage, flexible types |
| **Reserved Instances** | **1 or 3 year lease** of a model | Up to 72% | Instance attributes for 1 or 3 years | Steady 24/7 workloads (databases) |
| **Spot Instances** | **Standby car**: very cheap, can be recalled with 2 minutes' notice | Up to 90% | None | Fault-tolerant, flexible: batch, CI, big data, image rendering |
| **Dedicated Host** | Rent the **whole garage** | Varies | On-Demand or reserved | **Bring your own licence** (per-socket/per-core), compliance |
| **Dedicated Instance** | Your car on a floor **nobody else uses** | Varies | None | Hardware not shared with other customers, no host control |
| **Capacity Reservation** | **Book a parking spot** in one AZ | None by itself (combine with Savings Plans or Regional RIs) | Any duration, you pay whether you use it or not | Must-have capacity in a specific AZ for an event or DR |

**Hook: "Taxi, Pledge, Lease, Standby, Garage, Booking"**

### Reserved Instances: the details
| | **Standard RI** | **Convertible RI** |
|---|---|---|
| Discount | Up to 72% | Up to 66% |
| Change instance family / OS? | ❌ (size can flex within a family for regional Linux RIs) | ✅ exchange for another RI of equal or greater value |
| Sell on RI Marketplace? | ✅ | ❌ |

- **Payment:** No Upfront < Partial Upfront < **All Upfront** (biggest discount). Same for Savings Plans.
- **Scope:** **Regional** RI = discount applies in any AZ, no capacity reserved. **Zonal** RI = **reserves capacity** in one AZ.

### Savings Plans: the details
| | **Compute Savings Plan** | **EC2 Instance Savings Plan** |
|---|---|---|
| Discount | Up to 66% | Up to 72% |
| Flexibility | Any family, size, Region, OS, tenancy. Also **Fargate and Lambda** | One instance **family in one Region** (size, OS, tenancy flexible) |

**AWS today recommends Savings Plans over RIs** for most EC2 use. The exam still asks about both.

### Spot: the details
- You get spare EC2 capacity at the current **Spot price** (set by long-term supply and demand, not by bidding wars).
- AWS can **interrupt** with a **2-minute warning** (and sometimes an earlier **rebalance recommendation**). Interrupt action: terminate (default), stop or hibernate.
- A **persistent Spot request** relaunches instances after interruption. To end it: **cancel the request first, then terminate the instances** (otherwise the request starts new ones).
- **Spot Fleet / EC2 Fleet** mix Spot and On-Demand across many types and AZs. Allocation strategies: **price-capacity-optimized** (recommended), capacity-optimized, lowest-price, diversified.
- **Never** for: databases, anything that can't stop at short notice.

### Dedicated Host vs Dedicated Instance

| | Dedicated Host | Dedicated Instance |
|---|---|---|
| Physical server just for you | ✅ | ✅ |
| See sockets/cores, control placement | ✅ | ❌ |
| **BYOL** per-socket/per-core licences | ✅ | ❌ |
| Billing | Per host | Per instance |

### Which option? Example
A 24/7 web app with a known minimum of 4 servers, extra servers at lunchtime, and nightly image resizing:
- **4 always-on servers** → Savings Plan or Reserved
- **Lunchtime peak** → On-Demand (via Auto Scaling)
- **Nightly image job** → Spot

---

## Exam tips (SAA-C03)
- **"Steady, predictable, 1 or 3 years"** → Reserved Instances or **Savings Plans**. Want to change family/Region later → **Compute Savings Plan** or **Convertible RI**.
- **"Cheapest, can be interrupted, batch / fault-tolerant / stateless"** → **Spot**.
- **"Short-term, unpredictable, cannot be interrupted"** → **On-Demand**.
- **"Licences per socket/core" or "bring your own licence"** → **Dedicated Host**.
- **"Hardware not shared, no licence need"** → **Dedicated Instance** (or Dedicated Host).
- **"Guarantee capacity in one AZ for an event, no long commitment"** → **On-Demand Capacity Reservation**.
- **"Instances take too long to boot because they install packages"** → **golden AMI** (or EC2 Image Builder).
- **"Use our approved AMI in another account"** → share AMI via **launch permissions** (account, OU or organization). Encrypted → **customer managed KMS key** shared with that account.
- **"Use the AMI in another Region"** → **copy-image** first.
- **"App on EC2 needs S3 / DynamoDB"** → **IAM role** (instance profile).
- **"Allow DB access only from the web tier"** → DB SG with source = **web tier security group**.
- **"Connection times out"** → security group. **"Connection refused"** → app not running.
- **"Access instances with no SSH port and no keys, with audit"** → **Session Manager**.
- **"In-memory database / cache"** → **R** family. **"HPC / batch / encoding"** → **C** family. **"High disk IOPS on local storage"** → **I** family.

## Common traps
- Security groups have **no Deny rules**. Blocking one IP needs a **network ACL**.
- Security groups are **stateful**: you do **not** need an outbound rule for replies.
- The **auto-assigned public IP changes** on stop/start. Need a fixed one → Elastic IP.
- **User data runs once**, on first boot only, as root. Stop/start does not run it again.
- An AMI is **regional**: you can't launch an AMI from `us-east-1` in `eu-west-1` without copying.
- AMIs encrypted with the **AWS managed key cannot be shared**.
- Stopping an instance stops **compute** charges but **not EBS** charges.
- Terminating deletes the **root** volume by default; extra volumes survive by default.
- Spot: cancel the **request** before terminating, or the instances come back.
- **Capacity Reservations** give no discount on their own, and you pay even if unused.
- A **Regional** RI gives a discount only. Only a **Zonal** RI reserves capacity.
- Losing a `.pem` key: AWS cannot give it back.

## Recall check
- [ ] Can I explain EC2 with the car rental garage analogy, in 2 minutes?
- [ ] What are the 7 launch choices?
- [ ] What does each part of `c7g.4xlarge` mean?
- [ ] T-M-C-R-I-G: which family for an in-memory cache? For video encoding?
- [ ] What is a golden AMI? What do I bake, and what do I bootstrap?
- [ ] How do I share an AMI with another account, and what extra step for an encrypted one?
- [ ] When does user data run, and as which user?
- [ ] Name 3 security group facts (allow only, stateful, can reference other SGs).
- [ ] Timeout vs refused: what does each tell me?
- [ ] Taxi, Pledge, Lease, Standby, Garage, Booking: match each to a purchasing option and a use case.

## Practice this section
Hands-on labs, user-data scripts, CLI and boto3 scripts and a quiz: [Day 3 practice pack](../days/day-03-ec2/README.md)

**Day 3 reading path:** ← [Overview](../days/day-03-ec2/README.md) · [Step 2: Lab 1](../days/day-03-ec2/lab-01-launch-web-server.md) →

## My notes
_Add your own notes here._
