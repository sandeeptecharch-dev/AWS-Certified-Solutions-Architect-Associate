# Lab 2: The glovebox and the shared warehouse (instance store and EFS)

> **City analogy:** First you look in a car's **glovebox** (instance store): fast, built in, and emptied when the car goes back to the lot. Then you build a big **shared warehouse** at the depot (EFS) with a **door in every district** (mount target per AZ), and two cars from **two different districts** write in the same **guestbook**.

**Time:** 30 minutes · **Cost:** Part A is optional and costs about 5-10 US cents (an instance type with instance store, for 15 minutes). Part B: two `t3.micro` + a few KB in EFS, close to nothing · **Where:** EC2 + EFS consoles, CloudShell

> These steps and scripts were written against the AWS documentation but **not run against a real account**.

## Part A (optional): The glovebox empties on stop

### Step 1: Find a car with a glovebox

```bash
cd day-04-ec2-advanced/scripts
bash cpu-nitro.sh m6id.large m7gd.medium c6id.large i4i.large
```
Look at **InstanceStoreGB**. Only types with a **`d`** and the **I** family have one. `t3.micro` has none.

### Step 2: Launch one for 15 minutes

```bash
NAME=city-glovebox INSTANCE_TYPE=m6id.large bash launch-lab-cars.sh
```
(About 10 US cents an hour On-Demand in us-east-1. If the type isn't offered in your Region, try `c6id.large`.)

### Step 3: Put something in the glovebox
Connect to `city-glovebox` with Instance Connect:

```bash
lsblk                                   # nvme0n1 = EBS root, nvme1n1 = the instance store disk (Amazon EC2 NVMe Instance Storage)
sudo nvme list 2>/dev/null || true      # model column says "Instance Storage"
sudo mkfs -t xfs /dev/nvme1n1
sudo mkdir -p /mnt/glovebox && sudo mount /dev/nvme1n1 /mnt/glovebox
echo "sunglasses" | sudo tee /mnt/glovebox/note.txt
echo "on the EBS root" | sudo tee /home/ec2-user/root-note.txt
```

### Step 4: Reboot, then stop and start
1. **Reboot** the instance (console → **Instance state** → **Reboot**). Reconnect, `sudo mount /dev/nvme1n1 /mnt/glovebox && cat /mnt/glovebox/note.txt`: still there. **Reboot keeps the glovebox.**
2. **Stop** the instance, wait, **Start** it. Reconnect:

```bash
cat /home/ec2-user/root-note.txt        # still there: EBS survives a stop
lsblk                                   # the instance store disk is back, but...
sudo file -s /dev/nvme1n1               # "data": blank, no file system. The glovebox was emptied
```

> **Stop = the car went back to the lot** and may come out on a **different host**. Instance store data is gone. Use it only for cache, scratch, or data copied elsewhere.

3. **Terminate** `city-glovebox` now (console → **Instance state** → **Terminate**). It's the priciest thing today.

## Part B: The shared warehouse (EFS)

You need **two cars in two AZs**. `city-car-a` is in the first AZ from Lab 1. If you didn't launch `city-car-c` in Lab 1:

```bash
NAME=city-car-c AZ_INDEX=1 bash launch-lab-cars.sh
```

### Step 5: Build the warehouse (console walk-through)
Do this in the console once to see the choices, then **cancel** at the last screen and use the script (it tags and wires the security groups for you).

1. **EFS** → **Create file system** → **Customize**.
2. **File system type:** **Regional** (vs **One Zone**). Read the note: Regional stores data across **multiple AZs**.
3. **Lifecycle management:** Transition into **Infrequent Access** after 30 days, into **Archive** after 90 days. That's how you keep EFS cheap.
4. **Encryption:** on. **Throughput mode:** **Elastic** (pay for what you use). Open **Additional settings**: **Performance mode: General Purpose**.
5. **Next** → **Network**: one **mount target** per AZ, each with a **security group**. Stop here: **Cancel**.

### Step 6: Build them with the script

```bash
bash efs-setup.sh
```

It creates:
- `city-efs-sg`: allows **NFS port 2049** only from cars wearing `city-day4-sg` (a security group reference, like Day 3's badges)
- `city-warehouse`: encrypted EFS, Elastic throughput, lifecycle to IA after 30 days
- a **mount target** (a door, which is an ENI) in **every** default subnet

Copy the `fs-...` ID it prints. Wait 1-2 minutes for the mount targets to show `available`.

### Step 7: Open the warehouse from car A
Connect to `city-car-a`. Paste [`scripts/mount-efs.sh`](scripts/mount-efs.sh) into the terminal (`cat > mount-efs.sh`, paste, then **Ctrl-D**) and run:

```bash
bash mount-efs.sh fs-0123456789abcdef0  # your ID
```

You should see `hello from city-car-a in us-east-1a` in the guestbook, and `df` showing type **nfs4** with a size of **8.0E** (exabytes: EFS has no fixed size).

### Step 8: Open the same warehouse from car C, in another AZ
Connect to `city-car-c`, do the same. The guestbook now has **both** lines: two cars, **two AZs**, **one file system**.

```bash
echo "car C was here" | sudo tee /mnt/warehouse/from-c.txt
```
Back in `city-car-a`: `ls /mnt/warehouse` shows `from-c.txt` at once.

> Try that with an EBS volume: impossible. EBS = one car, one AZ. EFS = many cars, many AZs.

### Step 9: Break the door on purpose
1. **EC2** → **Security Groups** → `city-efs-sg` → **Edit inbound rules** → delete the 2049 rule → **Save**.
2. On `city-car-c`: `sudo umount /mnt/warehouse && sudo mount -t efs -o tls fs-...:/ /mnt/warehouse`. It **hangs and times out**.
3. Put the rule back (NFS, 2049, source = security group `city-day4-sg`) and mount again: it works.

> **Exam trap:** "EC2 can't mount EFS, it times out" → the mount target's security group doesn't allow **port 2049** from the instance.

## Trailer, glovebox or warehouse?

| Need | Pick |
|---|---|
| Boot disk, keep data when the car is stopped | EBS (trailer) |
| Scratch space at millions of IOPS, OK to lose | Instance store (glovebox) |
| Same files on 10 web servers in 3 AZs | EFS (warehouse) |
| Windows file share | Not EFS: FSx for Windows (later section) |

## Keep for Lab 3
Keep `city-car-a` and `city-car-c`. EFS is cleaned up by `cleanup.sh`.

## Reflect
- Why did the instance store survive a **reboot** but not a **stop**? (Reboot = same host. Stop = the car can come back on a different host.)
- What did the **mount target** need in its security group, and from which source?
- Why did `df` show 8.0E for EFS? (It's elastic, no size to pick, you pay per GB stored.)

---

**Day 4 reading path:** ← [Step 2: Lab 1](lab-01-ebs-volumes-and-snapshots.md) · [Overview](README.md) · [Step 4: Lab 3](lab-03-placement-eip-eni.md) →
