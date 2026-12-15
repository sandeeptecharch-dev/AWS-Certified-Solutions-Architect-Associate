# 4. EC2 Advanced: storage, parking, plates and pausing

> **City analogy:** You already know the city's **car rental garage** (EC2). Today is about everything you hang **off and around** the car. The **luggage trailer** you hitch on (EBS volume), the **photocopy** of the trailer kept in the city archive (snapshot), the **glovebox** built into the car (instance store), the **shared warehouse** at the depot that any car can use (EFS), **how the garage parks** your cars (placement groups), your own **personalised number plate** (Elastic IP), the car's **SIM card** (ENI), **pausing** the car with the cabin exactly as you left it (hibernate), the **chassis** under every modern car (Nitro) and the **dashboard info screen** that needs a PIN (IMDSv2).

Topics in this section:
- EBS volumes: what they are, the AZ rule, delete on termination
- EBS volume types: gp3, gp2, io2 Block Express, io1, st1, sc1
- Elastic Volumes, Multi-Attach and EBS encryption
- EBS snapshots: copy, share, archive, Recycle Bin, Fast Snapshot Restore
- Instance store
- Amazon EFS, and EBS vs EFS vs instance store
- Placement groups: cluster, spread, partition
- Elastic IP addresses
- Elastic Network Interfaces (ENI), ENA and EFA
- EC2 hibernate
- Nitro, vCPUs and CPU options
- Instance metadata in depth (IMDSv2)

---

## Part 1: EBS volumes, the luggage trailer

An **EBS (Elastic Block Store) volume** is a **network drive** you attach to an instance. The instance sees it as a normal disk (`/dev/xvdf`, `/dev/nvme1n1`), you put a file system on it, and the data **outlives the instance**.

> **Analogy:** a **luggage trailer**. You hitch it to **one car**, it can be unhitched and hitched to another car, but it **stays in its district** (AZ). To get it to another district you photocopy it (snapshot) and rebuild it there.

| Fact | What it means |
|---|---|
| **Locked to one AZ** | A volume in `us-east-1a` can only attach to instances in `us-east-1a` |
| **One instance at a time** | Normally. Exception: **Multi-Attach** (io1/io2 only, Part 3) |
| **One instance, many volumes** | An instance can have many volumes attached |
| **Network drive** | A little latency vs a local disk, but can be detached and reattached fast |
| **Billed by provisioned size** | You pay for the GiB (and IOPS/throughput) you **provision**, even if empty, even if the instance is **stopped** |
| **Delete on termination** | **Root** volume: **yes** by default. **Extra** volumes: **no** by default. You can change both |
| **Replicated inside the AZ** | Protects against a disk failure, **not** an AZ failure. For that, use snapshots |

> **Exam habit:** "Keep the root volume when the instance is terminated" → turn **off** `DeleteOnTermination` for the root volume.

---

## Part 2: EBS volume types

Two families of trailer: **SSD** for lots of small, random reads and writes (**IOPS**), **HDD** for big, sequential streams (**throughput**).

| Type | Disk | Analogy | Size | Max IOPS | Max throughput | Boot? | Use for |
|---|---|---|---|---|---|---|---|
| **gp3** | SSD | Everyday trailer | 1 GiB to 64 TiB | **3,000 baseline**, up to 80,000 | 125 MiB/s baseline, up to 2,000 MiB/s | ✅ | Default for almost everything: boot, dev/test, most apps |
| **gp2** | SSD | Older everyday trailer | 1 GiB to 16 TiB | 3 per GiB, max 16,000 (small volumes burst to 3,000) | 250 MiB/s | ✅ | Legacy. Move to gp3 (cheaper, IOPS not tied to size) |
| **io2 Block Express** | SSD | **Armoured express** trailer | 4 GiB to 64 TiB | **256,000** | 4,000 MiB/s | ✅ | Critical databases, sub-millisecond latency, 99.999% durability |
| **io1** | SSD | Older armoured trailer | 4 GiB to 16 TiB | 64,000 (on Nitro) | 1,000 MiB/s | ✅ | Legacy provisioned-IOPS databases |
| **st1** | HDD | **Freight** trailer | 125 GiB to 16 TiB | 500 | **500 MiB/s** | ❌ | Big data, data warehouses, log processing |
| **sc1** | HDD | **Cold storage** shed | 125 GiB to 16 TiB | 250 | 250 MiB/s | ❌ | Rarely accessed data, lowest cost |

> **Note on numbers:** in September 2025 AWS raised gp3 to **64 TiB, 80,000 IOPS and 2,000 MiB/s** (it was 16 TiB, 16,000 and 1,000). Many practice exams still quote the old numbers. What the exam tests is the **pattern**: gp3 = cheap default with IOPS you set separately from size; io2 = highest IOPS; st1/sc1 = HDD, throughput, can't boot.

**Memory hook: gp General, io Intense, st Streaming, sc Sleepy.** And: **SSD can boot, HDD can't.**

### gp3 vs gp2 in one line
- **gp2:** IOPS grow with size (3 per GiB). Need 9,000 IOPS? Buy a 3,000 GiB volume, even if you only need 100 GiB.
- **gp3:** 3,000 IOPS and 125 MiB/s **free with any size**. Need more? Buy IOPS and throughput **separately** from size. Usually about 20% cheaper per GiB.

### Picking a type

| The question says... | Pick |
|---|---|
| General purpose, boot volume, cost-effective | **gp3** |
| More than 16,000 (or 80,000) IOPS, critical database, lowest latency | **io2 Block Express** |
| Must attach the same volume to several instances | **io1 / io2 Multi-Attach** |
| Big sequential reads (logs, Kafka, data warehouse), cheap | **st1** |
| Cold data, lowest cost, rarely read | **sc1** |
| Millions of IOPS, data can be lost (cache, scratch) | **Instance store** (Part 5) |

---

## Part 3: Elastic Volumes, Multi-Attach and encryption

### Elastic Volumes: resize the trailer while it's hitched
You can change a volume's **size, type, IOPS and throughput** while it is attached and in use. No downtime.
- After making it bigger, **extend the file system** inside the OS (`growpart` + `xfs_growfs` or `resize2fs`).
- You can only make a volume **bigger**, never smaller.
- Wait **6 hours** between modifications of the same volume.

### Multi-Attach: one trailer, several cars
- Only **io1 and io2**, only in **one AZ**, up to **16 Nitro instances**.
- Every instance has full read/write. Your app must handle concurrent writes, with a **cluster-aware file system** (not plain XFS or ext4).
- Use case: clustered Linux apps (for example a high-availability database cluster). Need a simple shared folder instead? That's **EFS**.

### EBS encryption: locks on the trailer
When a volume is encrypted (with **KMS**, AES-256):
- Data **at rest** on the volume is encrypted
- Data **in flight** between the instance and the volume is encrypted
- **Snapshots** of it are encrypted, and volumes made from those snapshots are encrypted
- Very little performance impact, handled by AWS. No extra EBS charge (KMS key use may cost)

**Encrypt an unencrypted volume (classic exam question):**
```
unencrypted volume ──► snapshot ──► COPY snapshot with "encrypt" ticked ──► create volume ──► attach
                                    (or create the volume straight from the unencrypted
                                     snapshot with encryption turned on)
```
**Encryption by default** is a per-Region account setting: every new volume and snapshot copy gets encrypted.

> **Analogy:** you can't fit a lock to a trailer already on the road. You photocopy it, and the new copy comes off the line **with a lock**.

---

## Part 4: EBS snapshots, the photocopy in the city archive

A **snapshot** is a point-in-time backup of a volume, stored in S3 by AWS (you don't see the bucket).

- **Incremental:** the first snapshot copies all used blocks, later ones only the changed blocks. Deleting an old snapshot is safe: AWS keeps any block a newer snapshot needs.
- You can take a snapshot of an attached volume, but for a consistent copy, **stop writes** (or stop the instance) first.
- **Restore** a snapshot into a new volume **in any AZ** of the Region.
- **Copy** a snapshot to **another Region** (disaster recovery, expansion).
- **Share** a snapshot with another account (unencrypted, or encrypted with a **customer managed KMS key** you also share).

**Moving a volume to another AZ or Region:**
```
volume (AZ a) ──► snapshot ──► create volume in AZ b                  (same Region)
                          └──► copy snapshot to Region 2 ──► create volume there
```

### Snapshot features to know

| Feature | Analogy | What it does |
|---|---|---|
| **EBS Snapshot Archive** | Basement of the archive | Move a snapshot to a cheaper tier (about **75% cheaper**). Restoring takes **24 to 72 hours** |
| **Recycle Bin** | Shredder tray | Deleted snapshots (and AMIs) are kept for a **retention period** (1 day to 1 year) so you can recover them |
| **Fast Snapshot Restore (FSR)** | Pre-warmed copy | Volumes made from the snapshot give full performance at once, no "first read is slow". Costs extra, per AZ |
| **Data Lifecycle Manager (DLM)** / **AWS Backup** | Archive clerk | Take and delete snapshots on a schedule |

> **Why FSR exists:** a new volume made from a snapshot **lazy-loads** blocks from S3. The first read of each block is slow. Fix: read every block once (`fio` / `dd`) or pay for **FSR**.

---

## Part 5: Instance store, the glovebox

Some instance types come with **instance store**: disks **physically attached** to the host machine.

> **Analogy:** the **glovebox**. Built into the car, quickest thing to reach, but the garage **empties it** whenever the car goes back to the lot.

| | Instance store |
|---|---|
| Speed | Very high: **hundreds of thousands to millions of IOPS** (local NVMe) |
| Survives **reboot** | ✅ Yes |
| Survives **stop, hibernate, terminate** | ❌ **No**, data is lost |
| Survives **host hardware failure** | ❌ No |
| Cost | Included in the instance price |
| Which types | Types with a **`d`** (`m7gd`, `c6id`, `r6id`) and the **I** family (`i4i`, `i7ie`) |
| Good for | Caches, buffers, scratch data, temporary files, data replicated across instances (Cassandra, Kafka) |

You can't detach it, resize it or snapshot it with EBS snapshots. Backups and replication are **your** job.

> **Exam cue:** "very high IOPS, data is temporary or already replicated" → **instance store**. "Must survive a stop" → **EBS**.

---

## Part 6: Amazon EFS, the shared warehouse at the depot

**EFS (Elastic File System)** is a managed **NFS** file system (NFSv4.1) that **many** Linux instances can mount at the same time, **across many AZs**.

> **Analogy:** a big **shared warehouse** at the city depot. Cars from any district drive up and use the same shelves. It grows as you put things in, and you pay for what's inside.

- **Linux only** (POSIX). For Windows, use **FSx for Windows File Server** (later section).
- **No capacity planning:** grows and shrinks automatically, pay **per GB used**.
- **Several times dearer per GB than gp3**, but shared and elastic.
- You create a **mount target** in each AZ (an ENI in a subnet). Its **security group** must allow **NFS, port 2049** from your instances.
- Encryption at rest with KMS, in transit with TLS (the `efs-utils` mount helper option `tls`).

| Setting | Options | Pick |
|---|---|---|
| **Availability** | **Regional** (Multi-AZ, default), **One Zone** | One Zone is cheaper, for dev or data you can recreate |
| **Storage classes** | **Standard**, **Infrequent Access (IA)**, **Archive** | A **lifecycle policy** moves files not read for N days to IA/Archive. Big savings |
| **Throughput mode** | **Elastic** (default, recommended), Provisioned, Bursting | Elastic for spiky or unknown; Provisioned for steady high throughput with small data |
| **Performance mode** | **General Purpose** (default), Max I/O (legacy) | General Purpose for nearly everything (web serving, CMS) |

**Use cases:** shared web content (WordPress `wp-content`), home directories, content management, shared data for containers and Lambda.

### Trailer, glovebox or warehouse?

| | 🧳 **EBS** (trailer) | 🧤 **Instance store** (glovebox) | 🗄️ **EFS** (shared warehouse) |
|---|---|---|---|
| Attached to | **One** instance (Multi-Attach io1/io2: up to 16) | The **one** instance on that host | **Hundreds** of instances |
| Scope | **One AZ** | One **host** | **Multi-AZ** (Regional) or One Zone |
| Survives stop | ✅ | ❌ | ✅ (separate service) |
| OS | Any | Any | **Linux** |
| Pay for | **Provisioned** size | Nothing extra | **Used** GB |
| Speed | Good to very high | **Highest** | Good, scales with use |
| Pick when | Boot disks, databases on one server | Cache, scratch, replicated data | Shared files across servers and AZs |

**Memory hook: Trailer, Glovebox, Warehouse.**

---

## Part 7: Placement groups, how the garage parks your cars

By default AWS spreads your instances across its hardware as it likes. A **placement group** tells it how you want them parked. Creating one is **free**.

| Strategy | Analogy | How | Pro | Con | Use for |
|---|---|---|---|---|---|
| **Cluster** | **Huddle**: bumper to bumper in one bay | Close together, **one AZ**, low-latency network | **Lowest latency, highest throughput** between instances | One rack failure can take **all** of them | **HPC**, tightly coupled jobs, big data jobs that must finish fast |
| **Spread** | **Scatter**: every car in a different bay | Each instance on **distinct hardware** (rack). Can span AZs | Lowest chance of failing together | Max **7 running instances per AZ** per group | A small number of **critical** instances that must not fail together |
| **Partition** | **Rows**: cars grouped in separate rows | Up to **7 partitions per AZ**, each on its own racks. Can span AZs. **Hundreds** of instances | A rack failure hits only **one partition** | App must be rack-aware to benefit | **Big distributed systems**: **HDFS, HBase, Cassandra, Kafka** |

**Memory hook: Huddle, Scatter, Rows.**

Tips:
- Cluster: launch all instances **in one request**, with the **same instance type**, or you may get an "insufficient capacity" error. Retrying later often works.
- Partition: an instance can read its **partition number** from instance metadata, so the app can keep replicas in different partitions.
- To move an existing instance in or out of a group: **stop** it, `modify-instance-placement`, then start.

---

## Part 8: Elastic IP, your personalised number plate

The **auto-assigned public IPv4 changes** on stop/start. An **Elastic IP (EIP)** is a **static** public IPv4 address that **your account owns** in a Region until you release it.

> **Analogy:** a **personalised number plate**. It stays yours, you can bolt it onto another car in seconds, and you keep paying for it even when it sits in a drawer.

- Attach it to an **instance** or an **ENI**. Remap it to another instance quickly to **mask a failure**.
- **Survives stop/start.** Gone only when you release it.
- **Default limit: 5 per Region** (you can ask for more).
- **Cost:** every public IPv4 address costs a small hourly fee (about **0.5 US cent per hour**), attached or not. An **unattached** EIP is pure waste.

> **Architect's view:** EIPs are usually a sign of a fragile design. Prefer a **DNS name** (Route 53) or a **load balancer** in front of your instances. Use an EIP when something truly needs a fixed IP (for example a partner's firewall allow-list).

---

## Part 9: ENI, the car's SIM card

An **Elastic Network Interface (ENI)** is a **virtual network card** in a VPC. Every instance has a primary ENI (`eth0`). You can create more.

> **Analogy:** the car's **SIM card**. It carries the phone numbers (IPs) and the device ID (MAC address). Pull it out of one car and slot it into **another car in the same district** (AZ): the numbers come with it.

An ENI can have:
- One **primary private IPv4** and one or more **secondary private IPv4s**
- One **Elastic IP** per private IPv4, and one public IPv4
- One or more **IPv6** addresses
- One or more **security groups**
- A **MAC address**, and a **source/destination check** flag (turn off for NAT or firewall appliances)

Rules:
- **Bound to one AZ** (it lives in a subnet).
- You can create it on its own and **attach or detach** it from instances (hot attach), **except** the primary ENI.
- How many ENIs and IPs an instance can have depends on its **type** (bigger = more).

**Use cases:** **failover** (move the ENI, and its IP and MAC, to a standby instance), a separate **management network**, dual-homed **network appliances**, software licensed to a **MAC address**.

### Faster network cards

| | What | Exam cue |
|---|---|---|
| **ENA** (Elastic Network Adapter) | **Enhanced networking**: higher bandwidth (up to 100+ Gbps on big types), lower latency, more packets per second. On by default on modern types | "Improve network performance between instances" |
| **EFA** (Elastic Fabric Adapter) | ENA + OS-bypass for **HPC** with **MPI**, Linux | "Tightly coupled HPC, MPI" → **EFA + cluster placement group** |

---

## Part 10: EC2 hibernate, pausing the car with the engine warm

**Stop** = everything in memory is lost, the OS boots from scratch next time. **Hibernate** = the instance writes its **RAM to the root EBS volume**, then stops. On start, RAM is loaded back: processes, open files and caches **carry on where they were**.

> **Analogy:** you park and **pause** the car. Everything in the cabin (RAM), the satnav route, the radio station, the half-eaten sandwich, is packed into the **boot** (root EBS volume) and laid out **exactly as before** when you return.

```
running ─hibernate─► stopping (RAM ─► root EBS) ─► stopped ─start─► running (RAM restored, uptime continues)
```

**Prerequisites:**
- **Enable at launch.** You can't turn it on for an existing instance.
- **Root volume:** **EBS** (not instance store), **encrypted**, and **big enough** for the OS + the RAM.
- **RAM: under 150 GiB** for Linux (16 GiB or less for Windows). Not bare metal.
- **On-Demand** or **Spot** (persistent request). Supported families include C, M, R, T and others.
- Older study material says an instance can't stay hibernated for more than **60 days**. The current AWS prerequisites page doesn't list that limit.

**Billing:** while hibernated you pay **no compute**, only **EBS** (and any public IP). Instance store data is lost.

**Use for:** long-running processes you don't want to restart, apps that are **slow to warm up** (big in-memory caches), saving RAM state for later.

---

## Part 11: Nitro, vCPUs and CPU options

### Nitro: the chassis under every modern car
The **AWS Nitro System** is the platform under modern instances: a lightweight **Nitro hypervisor** plus dedicated **Nitro Cards** that handle networking, EBS and security in hardware.
- Near **bare-metal** performance (and real **bare metal** instances, `*.metal`)
- Faster networking (**ENA**, EFA) and **higher EBS performance** (io2 Block Express and Multi-Attach need Nitro)
- Better **security** (no operator access, Nitro Security Chip) and **Nitro Enclaves** for isolated processing of very sensitive data
- **Exam cue:** "highest EBS IOPS" or "enhanced networking" usually means a **Nitro-based** type. All current-generation types (from C5/M5 on, plus every Graviton type) are Nitro.

### vCPU: the engine's cylinders
- A **vCPU** = one **thread** of a physical CPU core.
- Most Intel/AMD instances: **2 threads per core** (Hyper-Threading / SMT). `m7i.xlarge` = 4 vCPUs = 2 cores × 2 threads.
- **Graviton** (`g` types) and AMD 7th generation (`m7a`): **1 vCPU = 1 physical core**.

### CPU options
At launch you can set **fewer cores** and/or **1 thread per core** while keeping the instance's memory and network:
- **Per-core licensing** (for example a database licensed per core): fewer cores = lower licence bill.
- **HPC** jobs that run faster without Hyper-Threading.

You can see each type's defaults with `aws ec2 describe-instance-types` (`VCpuInfo`). AWS has also added a way to change CPU options on a **stopped** instance.

---

## Part 12: Instance metadata in depth (IMDSv2)

**IMDS** (Instance Metadata Service) is the **dashboard info screen** inside every car: the instance asks `http://169.254.169.254` "who am I?" and gets its ID, type, AZ, IPs, user data and **temporary credentials of its IAM role**.

| | **IMDSv1** | **IMDSv2** |
|---|---|---|
| How | Plain `GET`, no questions asked | First `PUT` to get a **session token** (TTL up to 6 hours), then `GET` with the token header |
| Risk | An **SSRF** bug in your app can leak the role's credentials | The PUT + header step blocks most SSRF and open-proxy attacks |
| Analogy | Info screen anyone can read through the window | Info screen that needs a **PIN** |

```bash
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/iam/security-credentials/
```

**Enforce IMDSv2:**
- New instances: **Metadata version = V2 only (token required)**, or an AMI set to v2 only (**Amazon Linux 2023 is v2-only by default**).
- Existing instance: `aws ec2 modify-instance-metadata-options --instance-id i-... --http-tokens required`
- Whole account: set the **account-level default** for the Region, and use an **SCP** or IAM condition `ec2:MetadataHttpTokens` = `required` to block launches without it.
- Find who still uses v1: CloudWatch metric **`MetadataNoToken`**.
- **Hop limit:** set to **2** if **containers** on the instance need IMDS (1 blocks them).
- You can also **turn IMDS off** completely (`--http-endpoint disabled`).

---

## How it fits together

```
                    ┌──────────────────── one AZ ────────────────────┐
 EFS (Regional) ◄───┼── mount target (ENI, port 2049)                 │
 shared warehouse     │        ▲ NFS                                    │
                    │   ┌────┴──────────────┐                         │
 Elastic IP ────────┼──►│ ENI ──► instance  │── instance store        │
 (number plate)     │   │ (SIM)    (car)    │   (glovebox, lost on stop)
                    │   └────┬──────────────┘                         │
                    │        │ attached                               │
                    │   EBS volume (trailer, same AZ) ────────────────┼──► snapshot (S3) ──► other AZ / Region
                    │                                                 │
                    │   placement group = which racks the cars use    │
                    └─────────────────────────────────────────────────┘
```

---

## Exam tips (SAA-C03)
- **"Cheapest general-purpose SSD", "boot volume"** → **gp3**.
- **"More than 16,000 IOPS / highest IOPS / sub-ms latency database"** → **io2 Block Express** (on a Nitro instance).
- **"Throughput-intensive, sequential, big data, cheap"** → **st1**. **"Cold, infrequent, lowest cost"** → **sc1**. Neither can be a boot volume.
- **"Several instances must write to the same block volume"** → **io1/io2 Multi-Attach** (same AZ, up to 16). **"Shared file system across AZs"** → **EFS**.
- **"Move an EBS volume to another AZ / Region"** → **snapshot** (copy it for another Region), then create a volume.
- **"Encrypt an existing unencrypted volume"** → snapshot → copy with encryption → new volume.
- **"Very high IOPS, temporary / replicated data"** → **instance store**. Lost on stop/terminate.
- **"Low latency between nodes, HPC"** → **cluster** placement group (+ **EFA** for MPI).
- **"Critical instances must not fail together"** → **spread** (7 per AZ).
- **"HDFS / Cassandra / Kafka, rack aware"** → **partition**.
- **"Fixed public IP that survives stop/start"** → **Elastic IP** (but prefer DNS / load balancer).
- **"Fail over an IP + MAC to a standby instance"** → move the **ENI** (same AZ).
- **"Keep in-memory state, fast start after stop"** → **hibernate** (encrypted root EBS, enable at launch).
- **"Reduce per-core licence cost"** → **CPU options** (fewer cores / 1 thread per core) or a Dedicated Host.
- **"Protect role credentials from SSRF"** → enforce **IMDSv2** (`http-tokens required`).

## Common traps
- An EBS volume is **zonal**. You can't attach it to an instance in another AZ.
- **Extra** EBS volumes are **kept** on termination by default; the **root** volume is **deleted**. Both can be changed.
- A **stopped** instance still pays for its **EBS** volumes and any **Elastic IP**.
- **st1 and sc1 can't be boot volumes.**
- **gp2 IOPS depend on size**; gp3 IOPS don't. Moving gp2 → gp3 usually saves money.
- You can **grow** a volume, never **shrink** it. After growing, extend the **file system** too.
- **Multi-Attach** is io1/io2 only, one AZ, and needs a cluster-aware file system.
- A volume made from a snapshot is slow on **first read** (lazy loading) unless you use **FSR** or pre-read it.
- **Snapshot Archive** restores take **24-72 hours**: not for urgent restores.
- **Instance store** survives a **reboot** but **not** stop, hibernate or terminate.
- **EFS is Linux only**, and needs **port 2049** open on the mount target's security group.
- **Spread** placement group: **max 7 running instances per AZ** per group.
- **Cluster** placement group lives in **one AZ**: great speed, no AZ resilience.
- **ENIs are AZ-bound**: failover works only to an instance in the **same AZ**.
- **Hibernate** must be enabled **at launch**, needs an **encrypted** root volume, RAM **< 150 GiB**.
- Every public IPv4 address, including an **unused Elastic IP**, has an hourly charge.

## Recall check
- [ ] Can I explain EBS, snapshots, instance store and EFS with the trailer, photocopy, glovebox and warehouse, in 2 minutes?
- [ ] gp General, io Intense, st Streaming, sc Sleepy: which ones can boot?
- [ ] Why is gp3 usually better than gp2?
- [ ] How do I move a volume to another AZ? To another Region? How do I encrypt an unencrypted one?
- [ ] What do Snapshot Archive, Recycle Bin and Fast Snapshot Restore each do?
- [ ] Which survives a reboot / a stop: instance store, EBS?
- [ ] Trailer, Glovebox, Warehouse: pick one for a shared WordPress folder across 3 AZs.
- [ ] Huddle, Scatter, Rows: match each to cluster, spread, partition and a use case. What is the spread limit?
- [ ] Elastic IP vs auto-assigned public IP: what changes on stop/start, and what costs money?
- [ ] What does an ENI carry with it when I move it? What limits where I can move it?
- [ ] 4 prerequisites for hibernate?
- [ ] What is Nitro, and what is a vCPU on Intel vs Graviton?
- [ ] How do I force IMDSv2 on an existing instance, and on the whole account?

## Practice this section
Hands-on labs, CLI and boto3 scripts and a quiz: [Day 4 practice pack](../days/day-04-ec2-advanced/README.md)

**Day 4 reading path:** ← [Overview](../days/day-04-ec2-advanced/README.md) · [Step 2: Lab 1](../days/day-04-ec2-advanced/lab-01-ebs-volumes-and-snapshots.md) →

## My notes
_Add your own notes here._
