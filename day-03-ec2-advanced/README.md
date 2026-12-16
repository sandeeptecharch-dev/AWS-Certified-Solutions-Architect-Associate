# Day 4: EC2 Advanced (storage, placement, networking, hibernate)

> **Learn AWS with me · Day 04 / 25 · SAA-C03**
>
> **City analogy:** In the city's **car rental garage** (EC2), today is about everything you hang **off and around** the car. Hitch a **luggage trailer** (EBS volume) and keep a **photocopy** in the city archive (snapshot). Use the car's **glovebox** (instance store) and the depot's **shared warehouse** (EFS). Tell the garage **how to park** your cars (placement groups), bolt on a **personalised number plate** (Elastic IP), move the car's **SIM card** (ENI), **pause** the car with the engine warm (hibernate), look under the bonnet (Nitro, vCPUs) and lock the **dashboard info screen** with a PIN (IMDSv2).

This folder works like a handout. Read it from top to bottom: first the 5-minute explanation below, then follow the **reading path**.

---

## Reading path

| Step | Open | What you get | Time |
|---|---|---|---|
| 1 | [Theory notes: sections/04-ec2-advanced.md](../../sections/04-ec2-advanced.md) | The full chapter: EBS types, Elastic Volumes, Multi-Attach, encryption, snapshots, instance store, EFS, placement groups, EIP, ENI/ENA/EFA, hibernate, Nitro, vCPU, IMDSv2, exam tips, traps | 40 min |
| 2 | [Lab 1: The luggage trailer](lab-01-ebs-volumes-and-snapshots.md) | Prove the AZ rule, attach and mount a gp3 volume, grow it live, snapshot it, restore it encrypted in another AZ, Recycle Bin, EBS cost report | 35 min |
| 3 | [Lab 2: Glovebox and shared warehouse](lab-02-instance-store-and-efs.md) | (Optional) watch instance store empty on stop, build EFS with a mount target per AZ, share a file between two AZs, break and fix port 2049 | 30 min |
| 4 | [Lab 3: Parking, plates and SIM cards](lab-03-placement-eip-eni.md) | Cluster/spread/partition groups, public IP vs Elastic IP on stop/start, EIP cost audit, ENI failover with the same IP and MAC | 35 min |
| 5 | [Lab 4: Pause, bonnet and PIN](lab-04-hibernate-nitro-imds.md) | Hibernate vs stop (uptime keeps counting), Nitro vs Xen, cores and threads, CPU options for licences, enforce IMDSv2, clean up | 35 min |
| 6 | [Quiz](quiz.md) | 12 exam-style questions with answers. Target 10/12 | 15 min |

---

## EC2 Advanced in 5 minutes

### Around the car: 10 things to know

| Feature | City analogy | Remember |
|---|---|---|
| **EBS volume** | 🧳 **Luggage trailer** | Network drive, **one AZ**, one instance (Multi-Attach: io1/io2, up to 16). Pay for provisioned GiB |
| **EBS snapshot** | 📸 **Photocopy** in the archive | Incremental, in S3. Restore in **any AZ**, copy to **any Region** |
| **Instance store** | 🧤 **Glovebox** | Local NVMe, fastest. Survives **reboot**, lost on **stop / terminate** |
| **EFS** | 🗄️ **Shared warehouse** at the depot | NFS, **Linux**, **many instances, many AZs**, pay per GB used, port **2049** |
| **Placement group** | 🅿️ **How the garage parks** | Cluster, Spread, Partition. Free |
| **Elastic IP** | 🔖 **Personalised number plate** | Static public IPv4, survives stop/start, **5 per Region**, costs even when unused |
| **ENI** | 📶 **SIM card** | IPs + MAC + SGs. Move it to another car **in the same AZ** |
| **Hibernate** | ⏸️ **Pause with the engine warm** | RAM → **encrypted root EBS**. Enable **at launch**, RAM < 150 GiB |
| **Nitro / vCPU** | 🔧 **Chassis / cylinders** | Modern platform. vCPU = 1 thread. Intel 2 per core, Graviton 1 |
| **IMDSv2** | 🔢 **Info screen with a PIN** | Token first (PUT), then GET. Blocks SSRF |

### Pick the trailer: gp General, io Intense, st Streaming, sc Sleepy

| Type | Disk | For | Boot? |
|---|---|---|---|
| **gp3** | SSD | Default. 3,000 IOPS + 125 MiB/s free at any size, up to 80,000 IOPS | ✅ |
| **gp2** | SSD | Legacy. IOPS = 3 × GiB. Move to gp3 | ✅ |
| **io2 Block Express** | SSD | Critical DBs, up to 256,000 IOPS, sub-ms, Multi-Attach | ✅ |
| **st1** | HDD | Throughput: big data, logs, warehouses | ❌ |
| **sc1** | HDD | Cold, rarely read, cheapest | ❌ |

**SSD can boot, HDD can't.**

### Trailer, Glovebox, Warehouse

```
 🧳 EBS          one car · one AZ · survives stop · pay provisioned
 🧤 Instance st. one car · one host · gone on stop · fastest · free with the type
 🗄️ EFS          many cars · many AZs · Linux NFS · pay per GB used
```

### Park the cars: Huddle, Scatter, Rows

| Hook | Strategy | Where | Use |
|---|---|---|---|
| 🤝 **Huddle** | **Cluster** | Close together, **one AZ** | HPC, low latency (+ **EFA** for MPI) |
| 🎯 **Scatter** | **Spread** | Different racks, **max 7 per AZ** | A few critical instances |
| 🧱 **Rows** | **Partition** | Up to 7 rows per AZ, hundreds of instances | HDFS, Cassandra, Kafka |

### Moving things between districts

```
EBS volume, AZ a ──snapshot──► volume in AZ b           (copy the snapshot first for another Region)
Unencrypted vol  ──snapshot──► copy with encryption ──► new encrypted volume
ENI              ──────────────► another instance, SAME AZ only (IP + MAC + EIP travel)
```

### Exam cues

| The question says... | Pick |
|---|---|
| Cheapest SSD, boot volume | **gp3** |
| Highest IOPS, sub-ms database | **io2 Block Express** |
| Sequential big data, cheap, not boot | **st1** (cold: **sc1**) |
| Same block volume on several instances | **io1/io2 Multi-Attach** (one AZ) |
| Shared files across AZs, Linux | **EFS** |
| Temporary data, millions of IOPS | **Instance store** |
| Move a volume to another AZ / Region | **Snapshot** (+ copy) |
| Low-latency HPC, MPI | **Cluster** PG + **EFA** |
| Critical instances must not fail together | **Spread** PG |
| Fixed public IP across stop/start | **Elastic IP** (prefer DNS / load balancer) |
| Fail over IP + MAC | Move the **ENI** |
| Keep RAM state across a stop | **Hibernate** |
| Per-core licence, need the memory | **CPU options** |
| Stop SSRF stealing role credentials | **IMDSv2 required** |

---

## What you will be able to do by the end
- Explain EBS, snapshots, instance store and EFS with the trailer, photocopy, glovebox and warehouse
- Pick the right EBS volume type for 6 common workloads, and explain why gp3 beats gp2
- Create, attach, mount and live-resize a gp3 volume, then grow the file system
- Move a volume to another AZ and encrypt it, using snapshots
- Explain Snapshot Archive, Recycle Bin and Fast Snapshot Restore
- Build an EFS file system with a mount target per AZ and share files between AZs
- Choose cluster, spread or partition placement for a workload, and know the spread limit
- Explain when an Elastic IP is (and isn't) the right answer, and find unused ones
- Fail over an ENI with its IP and MAC to a standby instance
- Hibernate an instance and list its prerequisites
- Read vCPU, cores, threads and hypervisor for any type, and use CPU options for licensing
- Enforce IMDSv2 on an instance and across a Region

## Folder map

```
day-04-ec2-advanced/
├── README.md                              ← you are here (start)
├── lab-01-ebs-volumes-and-snapshots.md    ← step 2
├── lab-02-instance-store-and-efs.md       ← step 3
├── lab-03-placement-eip-eni.md            ← step 4
├── lab-04-hibernate-nitro-imds.md         ← step 5
├── scripts/                               ← used inside the labs
│   ├── launch-lab-cars.sh     Launch AL2023 lab cars in a chosen AZ (hibernate / placement group options)
│   ├── ebs-trailer.sh         Create + attach gp3, snapshot, restore encrypted in another AZ, copy to a Region
│   ├── ebs_report.py          boto3: unattached volumes, gp2 → gp3 savings, unencrypted, old snapshots
│   ├── efs-setup.sh           EFS + mount target per AZ + port 2049 security group reference
│   ├── mount-efs.sh           Run inside a car: mount EFS with TLS, sign the guestbook
│   ├── placement-groups.sh    Create cluster / spread / partition groups, show who is where
│   ├── eip-eni-failover.sh    ENI + Elastic IP on car A, fail over to car B
│   ├── eip_audit.py           boto3: Elastic IPs in the drawer and what they cost
│   ├── hibernate-demo.sh      Launch, hibernate, stop, start, time each
│   ├── cpu-nitro.sh           Hypervisor, vCPU, cores, threads, ENA/EFA, instance store per type
│   ├── imds-check.sh          Report IMDS settings, enforce IMDSv2, account defaults
│   └── cleanup.sh             Delete everything tagged Project=day04-city
└── quiz.md                                ← step 6
```

**Cost:** a few cents if you clean up the same day. `t3.micro` is free tier eligible in most accounts (check the label). Small charges: public IPv4 addresses and the Elastic IP (about 0.5 US cent per hour each), 1-2 GiB of gp3 and snapshots, a few KB in EFS. The optional instance store test in Lab 2 costs about 10 US cents an hour. Run `scripts/cleanup.sh` at the end of Lab 4.

**You need:** an AWS account, signed in as an admin user (not root), a **default VPC** with at least two AZs, and **AWS CloudShell** (CLI, Python and boto3 pre-installed). Upload this folder to CloudShell (**Actions** → **Upload file**, as a zip) or clone your repo.

> **Note:** the labs and scripts follow the AWS documentation but were **not run against a real AWS account** while writing them. If a console button has moved, look for the same words nearby.

## Day 4 checklist
- [ ] Read the theory notes and ticked the recall check
- [ ] Saw that a volume in another AZ can't be attached
- [ ] Mounted a gp3 volume, grew it live and grew the file system
- [ ] Snapshotted it and restored it **encrypted** in another AZ
- [ ] Created a Recycle Bin rule and ran `ebs_report.py`
- [ ] (Optional) Saw instance store survive a reboot and empty on stop
- [ ] Mounted EFS from two cars in two AZs and shared a file
- [ ] Broke and fixed the EFS mount with the port 2049 rule
- [ ] Launched two cars in a spread placement group and checked where they landed
- [ ] Watched the public IP change on stop/start, and an Elastic IP stay
- [ ] Moved an ENI with its IP, MAC and EIP to a standby car
- [ ] Hibernated a car and saw `uptime` keep counting
- [ ] Read cores and threads for Intel vs Graviton with `cpu-nitro.sh`
- [ ] Got a **401** from IMDS without a token and ran `imds-check.sh`
- [ ] Ran `cleanup.sh`: nothing tagged `day04-city` left
- [ ] Scored 10/12 or more on the quiz

---

**Start here →** [Step 1: Theory notes](../../sections/04-ec2-advanced.md)
