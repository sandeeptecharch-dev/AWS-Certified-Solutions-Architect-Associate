# Lab 4: Golden AMI and sharing it with another account

> **City analogy:** Your Lab 1 car is perfectly fitted. Send it back to the **factory** and say "build every new car exactly like this one" (a **golden AMI**). Then **lend the blueprint** to a partner garage (another AWS account) without giving it away. If the blueprint is in a **locked safe** (encrypted), lend them the **safe key** too (KMS).

**Time:** 35 minutes · **Cost:** a few cents: a second `t3.micro` for 15 minutes and 8 GiB of snapshot storage until cleanup · **Where:** CloudShell + EC2 console

You need `city-web-1` from Lab 1 running. Sharing (Part C) needs a **second AWS account** ID. If you don't have one, do Part C up to Step 7 with a made-up 12-digit ID and then remove it again, or skip to Part D.

> These steps and scripts were written against the AWS documentation but **not run against a real account**.

## Part A: Bake

### Step 1: Create the golden AMI
**Console way:** select `city-web-1` → **Actions** → **Image and templates** → **Create image** → name `city-golden-web-v1`, keep **Reboot instance** ticked, add tag `Project` = `day03-city` (choose **Tag image and snapshots together**) → **Create image**.

**CLI way:**

```bash
cd day-03-ec2/scripts
ID=$(aws ec2 describe-instances --filters Name=tag:Name,Values=city-web-1 Name=instance-state-name,Values=running \
  --query "Reservations[0].Instances[0].InstanceId" --output text)
bash golden-ami.sh $ID city-golden-web-v1
```

The instance reboots once, so the disk is consistent. Wait until the AMI is **Available** (**EC2** → **AMIs**, a few minutes).

### Step 2: Look at what you made
- **AMIs** → your AMI → **Owner** = your account, **Visibility** = Private, **Block devices** = one snapshot.
- **Elastic Block Store** → **Snapshots**: one new snapshot. **That is what you pay for**, until you deregister the AMI and delete the snapshot.

## Part B: Bake vs bootstrap

### Step 3: Launch from the golden AMI with NO user data

```bash
AMI=$(aws ec2 describe-images --owners self --filters Name=name,Values=city-golden-web-v1 --query "Images[0].ImageId" --output text)
AMI_ID=$AMI NAME=city-golden-1 USER_DATA=none bash launch-web-server.sh
```

Open the URL. The page loads **fast** (httpd is already installed), but look closely:

| On the page | Shows |
|---|---|
| Instance ID | the **old** instance (`city-web-1`) ❌ |
| Launched from AMI | the **old** Amazon Linux AMI ❌ |

> The page was **baked in** with old details. **Bake** the slow, stable stuff (packages), but **bootstrap** the per-instance stuff (names, IDs, config) at launch.

### Step 4: Golden AMI + small user data (the real pattern)

```bash
AMI_ID=$AMI NAME=city-golden-2 USER_DATA=../user-data/golden-boot.sh bash launch-web-server.sh
```

[`golden-boot.sh`](user-data/golden-boot.sh) only rewrites the page from the metadata. No `dnf install`. Now the page shows the **new** instance ID and the **golden AMI ID**.

### Step 5: Compare boot times
`launch-web-server.sh` printed "Web page up after N s since launch" each time:

| Launch | Page up after |
|---|---|
| Lab 1: plain AL2023 + full user data (`dnf update`, install httpd) | ___ s |
| Golden AMI + `golden-boot.sh` | ___ s |

The golden AMI is usually **much faster** because nothing is installed at boot. With Auto Scaling this is the difference between new servers taking minutes or seconds to help.

Terminate `city-golden-1` (the stale one). Keep `city-golden-2` until the end.

## Part C: Share the blueprint with another account

### Step 6: Check encryption first

```bash
bash share-ami.sh $AMI show
```

It prints the AMI's current launch permissions (empty = private). Behind the scenes `share-ami.sh` checks each snapshot:
- **Not encrypted** → can be shared straight away (default for a new account unless you turned on EBS encryption by default).
- **Encrypted with a customer managed KMS key** → can be shared, **and** the key policy must allow the other account (`kms:Decrypt`, `kms:DescribeKey`, `kms:CreateGrant`, `kms:ReEncrypt*`, `kms:GenerateDataKey*`).
- **Encrypted with the AWS managed key `aws/ebs`** → **cannot be shared**. The script stops and prints the `copy-image ... --kms-key-id` command to re-encrypt with your own key first.

### Step 7: Share with one account
**Console:** AMI → **Actions** → **Edit AMI permissions** → **Private** → **Add account ID** → enter the 12-digit ID → optionally tick **Add "create volume" permissions to the associated snapshots** (needed if they want to **copy** it) → **Save changes**.

**CLI:**

```bash
bash share-ami.sh $AMI account 111122223333                     # launch only
bash share-ami.sh $AMI account 111122223333 --with-snapshots    # launch + allow copy
```

### Step 8: In the other account (if you have one)
Sign in to the second account, **same Region** → **EC2** → **AMIs** → filter **Private images**. The AMI appears with **Owner** = your first account ID. **Launch instance from AMI** works like any other.

Things to notice:
- The other account **does not own** it. If you **deregister** it, they can't launch new instances from it (their running ones keep running).
- To keep their own copy: **Actions** → **Copy AMI** (needs the snapshot permission from Step 7). Now they own the copy.
- **Other Regions**: they won't see it there. AMIs are **regional**.

### Step 9: Share with a whole organization (read about it, or try it if you use AWS Organizations)

```bash
bash share-ami.sh $AMI org arn:aws:organizations::111122223333:organization/o-exampleorgid
bash share-ami.sh $AMI ou  arn:aws:organizations::111122223333:ou/o-exampleorgid/ou-examplerootid-exampleouid
```

Every account in the organization (or OU) can launch it, including accounts created later. This is how a platform team publishes **one approved golden AMI to the whole company**.

### Step 10: Take it back

```bash
bash share-ami.sh $AMI unshare 111122223333
```

## Part D (optional): Copy to another Region

```bash
bash copy-ami-region.sh $AMI eu-west-1
```

The copy in `eu-west-1` has a **new AMI ID**. You would share it there separately. Clean it with `REGION=eu-west-1 bash cleanup.sh`.

## Part E: Clean up everything from Day 3

```bash
bash cleanup.sh
```

It terminates every instance tagged `Project=day03-city`, **deregisters** the AMIs, **deletes their snapshots** (deregistering alone keeps billing you for the snapshots), and deletes the `city-*` security groups. Check **EC2** → Instances, AMIs, Snapshots and Security Groups are clean.

> If you created `city-web-sg` or `city-db-sg` in the console without the `Project` tag, delete them by hand.

## Reflect
- What do you bake into a golden AMI, and what do you leave for user data?
- Two ways to give every account in your company the golden AMI?
- Why can't you share an AMI encrypted with `aws/ebs`, and what is the fix?
- Which AWS service builds, tests and distributes golden AMIs automatically? (**EC2 Image Builder**.)

---

**Day 3 reading path:** ← [Step 4: Lab 3](lab-03-types-and-pricing.md) · [Overview](README.md) · [Step 6: Quiz](quiz.md) →
