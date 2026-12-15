# Lab 1: The luggage trailer (EBS volumes and snapshots)

> **City analogy:** You hitch a small **trailer** (EBS volume) to your car, load it, **resize it** while driving, take a **photocopy** of it (snapshot) for the city archive, and rebuild that copy as a **locked** trailer in **another district** (AZ). Along the way you prove that a trailer can't cross districts on its own.

**Time:** 35 minutes · **Cost:** a `t3.micro` (free tier eligible in most accounts) + a 1 GiB gp3 volume and its snapshot: a fraction of a cent for the lab · **Where:** EC2 console + CloudShell, signed in as your admin user (not root)

> These steps and scripts were written against the AWS documentation but **not run against a real account**. If a console label has moved, look for the same words nearby.

## Part A: Get a car

### Step 1: Launch `city-car-a`
In **CloudShell**, upload this folder (zip it, **Actions** → **Upload file**, then `unzip`), and run:

```bash
cd day-04-ec2-advanced/scripts
bash launch-lab-cars.sh                 # city-car-a, Amazon Linux 2023, t3.micro, first AZ
```

It creates the guard `city-day4-sg` (SSH only from EC2 Instance Connect) and prints the car's **AZ**. Write it down.

> Prefer the console? Launch an Amazon Linux 2023 `t3.micro` named `city-car-a`, tag `Project` = `day04-city`, in the **first** default subnet, with SSH allowed. Same result.

## Part B: Hitch a trailer

### Step 2: Create a volume in the console
1. **EC2** → **Elastic Block Store** → **Volumes** → **Create volume**.
2. **Volume type:** `gp3` · **Size:** `1` GiB · Note the **IOPS 3000** and **Throughput 125** defaults: free with any size.
3. **Availability Zone:** pick a **different** AZ from `city-car-a` on purpose. Tag `Name` = `wrong-district`, `Project` = `day04-city`. **Create volume**.
4. Select it → **Actions** → **Attach volume** → open the **Instance** list.

> `city-car-a` **is not in the list**. A trailer can only hitch to a car **in the same AZ**. That is the #1 EBS exam fact.

5. Select `wrong-district` → **Actions** → **Delete volume**.

### Step 3: Create one in the right district (CLI)

```bash
bash ebs-trailer.sh create              # 1 GiB gp3 "city-trailer-1" in city-car-a's AZ, attached as /dev/sdf
bash ebs-trailer.sh show
```

### Step 4: Format, mount and load it
Connect to `city-car-a` (**Connect** → **EC2 Instance Connect** → **Connect**) and run:

```bash
lsblk                                   # nvme0n1 = root (8G), nvme1n1 = your 1G trailer
sudo file -s /dev/nvme1n1               # "data" = empty, no file system yet
sudo mkfs -t xfs /dev/nvme1n1           # ONLY on a new, empty volume: this wipes it
sudo mkdir -p /mnt/trailer
sudo mount /dev/nvme1n1 /mnt/trailer
echo "packed in $(date -u) by city-car-a" | sudo tee /mnt/trailer/luggage.txt
df -hT /mnt/trailer
```

> On Nitro instances EBS volumes show up as **NVMe** devices (`/dev/nvme1n1`) even if you attached them as `/dev/sdf`. Older Xen types show `/dev/xvdf`.

## Part C: Resize the trailer while driving (Elastic Volumes)

### Step 5: Grow it and raise IOPS, no downtime
1. Console → **Volumes** → `city-trailer-1` → **Actions** → **Modify volume**.
2. **Size:** `2` · **IOPS:** `4000` · **Throughput:** `150` → **Modify** → confirm.
3. Watch **Volume state** show `in-use - optimizing`. The volume works the whole time.

CLI version: `aws ec2 modify-volume --volume-id vol-... --size 2 --iops 4000 --throughput 150`

### Step 6: Grow the file system too
Back in `city-car-a`:

```bash
lsblk                                   # nvme1n1 now 2G...
df -h /mnt/trailer                      # ...but the file system still says 1G
sudo xfs_growfs -d /mnt/trailer         # grow XFS to fill the volume (ext4: sudo resize2fs /dev/nvme1n1)
df -h /mnt/trailer                      # 2G
```

> You can **grow** but never **shrink** a volume. And you must wait **6 hours** before modifying the same volume again.

**Extra IOPS cost money:** set IOPS back to 3000 and throughput to 125 now if you plan to keep the volume (you can't for 6 hours, so just delete it at the end).

## Part D: Photocopy it and rebuild it in another district

### Step 7: Take a snapshot

```bash
# In city-car-a first: flush writes so the photocopy is consistent
sudo sync
```

```bash
# In CloudShell
bash ebs-trailer.sh snapshot            # snapshot city-trailer-snap, waits until complete
```

In the console: **Elastic Block Store** → **Snapshots**. Note: **Encryption: Not encrypted**, and the **Storage tier: Standard**.

### Step 8: Restore it, encrypted, in another AZ

```bash
bash ebs-trailer.sh restore             # city-trailer-2 in the 2nd AZ, --encrypted
bash ebs-trailer.sh show
```

Look at the table: `city-trailer-1` is **unencrypted** in AZ 1, `city-trailer-2` is **encrypted** in AZ 2, with the **same data**. You just did two exam answers at once:
- **Move a volume to another AZ** = snapshot → create volume in the new AZ
- **Encrypt an unencrypted volume** = snapshot → new volume (or snapshot copy) with encryption on

> Want to prove the data is there? Launch a car in AZ 2 (`NAME=city-car-c AZ_INDEX=1 bash launch-lab-cars.sh`, you'll need it in Lab 2 anyway), attach `city-trailer-2` in the console, then in that car: `sudo mkdir -p /mnt/t2 && sudo mount /dev/nvme1n1 /mnt/t2 && cat /mnt/t2/luggage.txt`. **Don't** run `mkfs` this time: it would wipe the data.

### Step 9 (optional): Copy the photocopy to another Region

```bash
bash ebs-trailer.sh copy eu-west-1      # any Region you like
```
That's the disaster recovery pattern. **Remember** to run `REGION=eu-west-1 bash cleanup.sh` at the end.

## Part E: The archive's extra rooms (read and click, no cost)

### Step 10: Recycle Bin
1. Search **Recycle Bin** in the console → **Create retention rule**.
2. **Resource type:** EBS snapshots · **Apply to all resources** · **Retention period:** 1 day · Name `city-shredder-tray` → **Create**.
3. Now deleted snapshots stay recoverable for a day. (Delete the rule at the end, or it keeps every deleted snapshot, and you pay for it, for a day.)

### Step 11: Look, don't buy
On your snapshot → **Actions**: find **Archive snapshot** (75% cheaper, 24-72 h to restore) and **Manage fast snapshot restore** (instant full-speed volumes, charged per AZ per hour). Don't turn them on: archive has a **90-day minimum**, FSR bills by the hour.

### Step 12: Run the inspector

```bash
python3 ebs_report.py                   # unattached volumes, gp2 → gp3 savings, unencrypted, old snapshots
```

## Part F: Keep for Lab 2
Keep `city-car-a` running (and `city-car-c` if you launched it). Trailers and snapshots are cleaned up by `cleanup.sh` at the end of Lab 4.

## Reflect
- Why couldn't `city-car-a` see the `wrong-district` volume? (EBS is **zonal**.)
- You grew the volume to 2 GiB but `df` said 1G. Why? (The **file system** must be grown too.)
- A snapshot is incremental. If you take one every hour of a 100 GiB volume that changes 1 GiB an hour, roughly how much do you store after a day? (About 100 + 24 GiB, not 2,400.)
- Which volume type would you pick for a 500 GiB **boot** volume, for 50,000 IOPS **database**, for 4 TiB of **logs** read in sequence? (gp3, io2 Block Express, st1.)

---

**Day 4 reading path:** ← [Step 1: Theory notes](../../sections/04-ec2-advanced.md) · [Overview](README.md) · [Step 3: Lab 2](lab-02-instance-store-and-efs.md) →
