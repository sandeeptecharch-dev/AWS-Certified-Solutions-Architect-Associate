# Day 4 Quiz: EC2 Advanced

12 exam-style questions. Answer first, then open the box to check. Target: **10/12**.

---

**1.** A company needs a boot volume for 200 web servers. It wants SSD performance at the lowest cost, with 3,000 IOPS on every volume regardless of size. Which volume type?

A. gp2 · B. gp3 · C. io2 Block Express · D. st1

<details><summary>Answer</summary>

**B.** **gp3** gives a **3,000 IOPS and 125 MiB/s baseline at any size**, and costs less per GiB than gp2. gp2 ties IOPS to size (3 per GiB), so a small gp2 volume gets fewer. io2 is far dearer. st1 is HDD and **can't boot**.
</details>

---

**2.** A critical OLTP database needs **150,000 IOPS** with sub-millisecond latency on a single volume. Which volume type?

A. gp3 · B. io1 · C. io2 Block Express · D. Instance store

<details><summary>Answer</summary>

**C.** **io2 Block Express** goes up to **256,000 IOPS** with sub-millisecond latency and 99.999% durability (on Nitro instances). gp3 tops out at 80,000 (16,000 in older material), io1 at 64,000. Instance store is fast but **lost on stop**: wrong for a database's only copy.
</details>

---

**3.** An EBS volume is attached to an instance in `us-east-1a`. The team must attach the same data to an instance in `us-east-1b`. What should they do?

A. Detach the volume and attach it to the new instance · B. Enable Multi-Attach · C. Create a snapshot, then create a volume from it in us-east-1b · D. Copy the volume with `copy-volume`

<details><summary>Answer</summary>

**C.** EBS volumes are **locked to one AZ**. To move one: **snapshot → create volume in the target AZ**. Multi-Attach works only **within one AZ**. There's no `copy-volume`. (Another Region? **Copy the snapshot** to that Region first.)
</details>

---

**4.** A company has many **unencrypted** EBS volumes and must encrypt them. What is the correct process?

A. Turn on encryption in the volume's settings · B. Snapshot the volume, copy the snapshot with encryption enabled, create a new volume from it, swap it in · C. Enable EBS encryption by default, which encrypts existing volumes · D. Use AWS KMS to encrypt the volume in place

<details><summary>Answer</summary>

**B.** You can't encrypt an existing volume in place. **Snapshot → copy (or restore) with encryption → new volume**. "Encryption by default" only affects **new** volumes and snapshot copies.
</details>

---

**5.** A big data job needs scratch space with **millions of IOPS** on each node. The data is temporary and rebuilt if lost. What is the most cost-effective storage?

A. io2 Block Express · B. EFS with Max I/O · C. Instance store · D. gp3 with maximum IOPS

<details><summary>Answer</summary>

**C.** **Instance store** (the glovebox): local NVMe, the highest IOPS, **included in the instance price**. Data is lost on stop or terminate, which is fine for scratch. Paying for io2 IOPS would cost far more.
</details>

---

**6.** A WordPress site runs on EC2 instances in an Auto Scaling group across **three AZs**. Uploaded media must be shared by all instances. Which storage?

A. One gp3 volume attached to all instances · B. io2 Multi-Attach · C. Amazon EFS · D. Instance store on each instance

<details><summary>Answer</summary>

**C.** **EFS**: a shared **NFS** file system that many Linux instances mount **across AZs**, growing automatically. gp3 can't be shared. Multi-Attach is **one AZ only** and needs a cluster-aware file system. Instance store isn't shared and is lost on stop.
</details>

---

**7.** EC2 instances can't mount an EFS file system: the mount command **times out**. What is the most likely cause?

A. The file system is in One Zone mode · B. The mount target's security group doesn't allow inbound TCP 2049 from the instances · C. EFS needs an Elastic IP · D. The instances use gp3 root volumes

<details><summary>Answer</summary>

**B.** A **timeout** means a guard ignored you (Day 3). The **mount target's security group** must allow **NFS port 2049** from the instances (best: source = the instances' security group).
</details>

---

**8.** An HPC application runs tightly coupled simulations using **MPI**. Nodes need the lowest possible latency and highest throughput between them. What should the architect use?

A. Spread placement group · B. Partition placement group · C. Cluster placement group with Elastic Fabric Adapter (EFA) · D. Instances in three AZs behind a load balancer

<details><summary>Answer</summary>

**C.** **Cluster** (Huddle) = close together in **one AZ**, lowest latency. **EFA** adds OS-bypass networking for **MPI**. Spread and partition are about **failure isolation**, not speed.
</details>

---

**9.** A company runs **6 critical instances** that must each be on **separate hardware** so that a single rack failure affects only one of them. Which placement strategy?

A. Cluster · B. Spread · C. Partition · D. Dedicated Host

<details><summary>Answer</summary>

**B.** **Spread** (Scatter): every instance on **distinct racks**, up to **7 running instances per AZ** per group. 6 fits. For hundreds of instances in rack-aware groups (Kafka, Cassandra, HDFS), use **partition**.
</details>

---

**10.** A legacy application's licence is tied to a **MAC address**. If the primary server fails, a standby instance in the **same AZ** must take over with the same MAC and private IP. What should the architect do?

A. Use an Elastic IP and move it · B. Attach a secondary ENI to the primary and move it to the standby on failure · C. Put both instances in a cluster placement group · D. Copy the AMI to the standby

<details><summary>Answer</summary>

**B.** An **ENI** (the SIM card) carries its **MAC address**, private IPs, any EIP and security groups. Detach it and attach it to the standby **in the same AZ**. An Elastic IP moves only the public IP, not the MAC.
</details>

---

**11.** An application takes 20 minutes to load a large in-memory cache after a restart. The instances are stopped every night to save money. How can the team make morning start-up fast?

A. Use a larger instance type · B. Enable hibernation at launch, with an encrypted EBS root volume big enough for RAM, and hibernate instead of stop · C. Store the cache on instance store · D. Use Spot Instances

<details><summary>Answer</summary>

**B.** **Hibernate** writes RAM to the **encrypted root EBS** volume and restores it on start: processes and caches come back warm. It must be **enabled at launch**, and Linux RAM must be **under 150 GiB**. Instance store is wiped on stop.
</details>

---

**12.** A security review finds that an SSRF bug in a web app could read the instance's **IAM role credentials** from the metadata service. What is the best fix on the EC2 side?

A. Remove the IAM role and store access keys on the instance · B. Require IMDSv2 (`http-tokens required`) on the instances · C. Block port 80 in the security group · D. Move the instance to a private subnet

<details><summary>Answer</summary>

**B.** **IMDSv2** needs a **session token from a PUT request** first (the PIN on the info screen), which stops most SSRF attacks. Never put access keys on instances. Security groups don't filter traffic to `169.254.169.254`.
</details>

---

## Score
- **11-12:** ready for EC2 advanced questions on the exam
- **8-10:** re-read the EBS types table and the placement groups part of the notes
- **under 8:** redo Labs 1 and 3, then try again tomorrow

---

**Day 4 reading path:** ← [Step 5: Lab 4](lab-04-hibernate-nitro-imds.md) · [Overview](README.md) · Done! 🎉
