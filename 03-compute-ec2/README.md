# Day 3: Amazon EC2 (Elastic Compute Cloud)

> **Learn AWS with me · Day 03 / 25 · SAA-C03**
>
> **City analogy:** EC2 is the city's **car rental garage**. Today you rent your first **car** (instance), leave the **valet a checklist** (user data) that turns it into a web server, post a **guard** at the door (security group), learn to read the **car brochure** (instance types) and the **price list** (purchasing options), then send your best car back to the **factory** to make a **golden AMI** and lend the blueprint to another account.

This folder works like a handout. Read it from top to bottom: first the 5-minute explanation below, then follow the **reading path**.

---

## Reading path

| Step | Open | What you get | Time |
|---|---|---|---|
| 1 | [Theory notes: sections/03-ec2.md](../../sections/03-ec2.md) | The full chapter: launch choices, types, AMIs, user data, connecting, security groups, IPs, lifecycle, pricing, exam tips, traps | 35 min |
| 2 | [Lab 1: Rent your first car](lab-01-launch-web-server.md) | Launch Amazon Linux 2023 with an httpd user-data script, connect with Instance Connect, read IMDSv2, stop/start and watch the public IP change | 30 min |
| 3 | [Lab 2: The guard at the car door](lab-02-security-groups.md) | Timeout vs refused, stateful rules, tighten SSH, reference a security group, audit open rules | 25 min |
| 4 | [Lab 3: Pick the car and the way to pay](lab-03-types-and-pricing.md) | Decode type names, compare types and Spot prices from the CLI, 8 purchasing-option scenarios, optional Spot launch | 25 min |
| 5 | [Lab 4: Golden AMI and sharing](lab-04-golden-ami-and-sharing.md) | Bake an AMI, bake vs bootstrap, compare boot times, share with an account or organization, encrypted AMI rules, copy to a Region, clean up | 35 min |
| 6 | [Quiz](quiz.md) | 12 exam-style questions with answers. Target 10/12 | 15 min |

---

## EC2 in 5 minutes

### The rental garage: 7 choices at every launch

| EC2 | City analogy | Remember |
|---|---|---|
| **Instance** | A **rented car** | A virtual server in **one AZ**. Billed per second while running |
| **AMI** | The **factory build** | OS + software. **Regional**: copy it to use in another Region |
| **Instance type** | The **car model** | `m7g.large` = family, generation, extras, size |
| **Key pair** | The **car key** | AWS keeps the lock (public key), you keep the key (`.pem`). Lose it, it's gone |
| **Security group** | The **guard** at the door | Allow-only, stateful, can trust "anyone wearing badge X" |
| **EBS root volume** | The **boot** | Survives stop, deleted on terminate (by default) |
| **User data** | The **valet's checklist** | Runs **once**, first boot, as **root** |

### Pick the car: T-M-C-R-I-G

| | Family | Car | For |
|---|---|---|---|
| **T** | Burstable | 🚗 Hatchback | Spiky, mostly idle: small sites, dev/test |
| **M** | General purpose | 🚙 Saloon | Balanced app servers |
| **C** | Compute | 🏎️ Sports car | Batch, encoding, HPC, gaming |
| **R** | Memory (RAM) | 🚚 Removal truck | In-memory caches, big databases |
| **I** | Storage (I/O) | 🚐 Cargo van | NoSQL, high local disk IOPS |
| **G** | Accelerated (Graphics) | 🏁 Race car | ML, GPU work |

### Pay for it: Taxi, Pledge, Lease, Standby, Garage, Booking

| Hook | Option | Discount | Use when |
|---|---|---|---|
| 🚕 **Taxi** | On-Demand | 0% | Short, unpredictable, can't be interrupted |
| 🤝 **Pledge** | Savings Plans ($/hour, 1 or 3 yr) | up to 72% | Steady use, want flexibility |
| 📝 **Lease** | Reserved Instances (1 or 3 yr) | up to 72% | Steady 24/7, same type |
| ⏱️ **Standby** | Spot | up to 90% | Can be stopped with 2 min warning: batch, CI |
| 🏢 **Garage** | Dedicated Host | varies | **BYOL** per socket/core, compliance |
| 🅿️ **Booking** | Capacity Reservation | none alone | Guaranteed capacity in **one AZ** |

### The guard at the door: security groups

```
Internet ──80/443──► [ web-sg ] web servers ──3306, source = web-sg──► [ db-sg ] database
                       allow-only · stateful · default: in DENY, out ALLOW
```

- **Timed out** → the guard ignored you (security group). **Refused** → you got in, nothing is listening.
- Ports: **22** SSH · **80** HTTP · **443** HTTPS · **3389** RDP.

### Bake vs bootstrap

| 🏭 **Bake** into a golden AMI | 🧾 **Bootstrap** with user data |
|---|---|
| Slow, stable: packages, agents, hardening | Fast, per instance: config, names, latest app |
| Fast boot | Slow boot if it installs things |

**Sharing an AMI:** add an **account**, **OU** or **organization** to launch permissions. Same Region only. Encrypted? Must be a **customer managed KMS key** shared with them (**never `aws/ebs`**).

### Exam cues

| The question says... | Pick |
|---|---|
| Fault-tolerant batch, cheapest | **Spot** |
| Steady 24/7 for 3 years | **Reserved / Savings Plan**, 3 yr, all upfront |
| Flexible across family, Region, Lambda | **Compute Savings Plan** |
| Per-core licences / BYOL | **Dedicated Host** |
| Capacity in one AZ for an event | **Capacity Reservation** |
| Instances slow to boot, install at start | **Golden AMI** / EC2 Image Builder |
| Same AMI in another account | Share **launch permissions** (account / OU / org) |
| Same AMI in another Region | **Copy** the AMI |
| DB reachable only from app tier | Source = **app security group** |
| Block one IP address | **Network ACL** (SGs can't deny) |

---

## What you will be able to do by the end
- Explain EC2 with the car rental analogy and name the 7 launch choices
- Launch a web server on Amazon Linux 2023 with a user-data script, from the console and the CLI
- Connect without a key pair (EC2 Instance Connect) and read instance metadata with IMDSv2
- Tell **timeout** from **refused**, and design security groups that reference each other
- Read any instance type name and pick a family for a workload
- Choose the right purchasing option for 8 common scenarios
- Bake a golden AMI, explain bake vs bootstrap, and share an AMI with an account or organization (and know the encryption rule)

## Folder map

```
day-03-ec2/
├── README.md                          ← you are here (start)
├── lab-01-launch-web-server.md        ← step 2
├── lab-02-security-groups.md          ← step 3
├── lab-03-types-and-pricing.md        ← step 4
├── lab-04-golden-ami-and-sharing.md   ← step 5
├── user-data/                         ← paste into "User data" at launch
│   ├── web-server-al2023.sh     Install httpd + page with instance details (IMDSv2)
│   └── golden-boot.sh           Small boot script for the golden AMI
├── scripts/                           ← used inside the labs
│   ├── launch-web-server.sh     Launch AL2023 + SG + user data from the CLI, time it
│   ├── sg_audit.py              boto3: find rules open to 0.0.0.0/0
│   ├── instance-types.sh        Compare types: vCPU, memory, arch, free tier
│   ├── spot_prices.py           boto3: latest Spot price per AZ, % saving
│   ├── golden-ami.sh            Bake an AMI from an instance and wait
│   ├── share-ami.sh             Share with account / OU / org, check encryption
│   ├── copy-ami-region.sh       Copy an AMI to another Region
│   └── cleanup.sh               Delete everything tagged Project=day03-city
└── quiz.md                            ← step 6
```

**Cost:** a few cents if you clean up. `t3.micro` is free tier eligible in most accounts (check the label); otherwise about 1 US cent per hour. Public IPv4 addresses and AMI snapshots have small charges. Run `scripts/cleanup.sh` at the end of Lab 4.

**You need:** an AWS account, signed in as an admin user (not root), and **AWS CloudShell** (CLI, Python and boto3 pre-installed). Upload this folder to CloudShell (**Actions** → **Upload file**, as a zip) or clone your repo. Lab 4 Part C needs a second account ID to share with (optional).

> **Note:** the labs and scripts follow the AWS documentation but were **not run against a real AWS account** while writing them. If a console button has moved, look for the same words nearby.

## Day 3 checklist
- [ ] Read the theory notes and ticked the recall check
- [ ] Launched `city-web-1` with user data and saw the web page
- [ ] Read `/var/log/cloud-init-output.log` and got a **401** from IMDS without a token
- [ ] Saw the public IP change after stop/start, and user data not run again
- [ ] Saw a **timeout** (no SG rule) and a **refused** (httpd stopped)
- [ ] Pinged with a security-group-reference rule, then took the badge away
- [ ] `sg_audit.py` shows no HIGH findings
- [ ] Decoded 4 type names and answered the 8 pricing scenarios
- [ ] Baked a golden AMI and compared boot times
- [ ] Shared (and unshared) an AMI, and can explain the encryption rule
- [ ] Ran `cleanup.sh`: no instances, AMIs, snapshots or `city-*` SGs left
- [ ] Scored 10/12 or more on the quiz

---

**Start here →** [Step 1: Theory notes](../../sections/03-ec2.md)
