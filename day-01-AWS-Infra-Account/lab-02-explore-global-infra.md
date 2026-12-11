# Lab 2: Explore AWS Global Infrastructure with the CLI

> **City analogy:** Lab 1 gave you a house. Now you take a **city tour**: list every city (Region), every neighbourhood (AZ), and the suburbs and railway-station stalls (Local and Wavelength Zones).

**Time:** 25 minutes · **Cost:** free (read-only commands) · **Where:** AWS CloudShell or any terminal with AWS CLI v2

Set your home Region once (change it to yours):

```bash
export AWS_REGION=ap-south-1
```

## Task 1: List all Regions

```bash
# Regions enabled for your account
aws ec2 describe-regions --query "Regions[].RegionName" --output table

# Every Region, including ones you must opt in to
aws ec2 describe-regions --all-regions \
  --query "Regions[].[RegionName,OptInStatus]" --output table
```

**Look for:** `opt-in-not-required` (on by default) vs `not-opted-in` (newer Regions you must enable first).

Friendly names come from AWS public parameters:

```bash
aws ssm get-parameter \
  --name /aws/service/global-infrastructure/regions/ap-south-1/longName \
  --query "Parameter.Value" --output text
# Asia Pacific (Mumbai)
```

Or run the script that does all Regions: `bash scripts/list-regions.sh`

## Task 2: List the AZs in your Region (Name vs ID)

```bash
aws ec2 describe-availability-zones \
  --query "AvailabilityZones[].[ZoneName,ZoneId,ZoneType,State]" \
  --output table
```

Example output (yours may map differently!):

```
-----------------------------------------------------------------
|                 DescribeAvailabilityZones                     |
+--------------+-----------+--------------------+---------------+
|  ap-south-1a |  aps1-az1 |  availability-zone |  available    |
|  ap-south-1b |  aps1-az3 |  availability-zone |  available    |
|  ap-south-1c |  aps1-az2 |  availability-zone |  available    |
+--------------+-----------+--------------------+---------------+
```

**Challenge:** ask a friend with a different AWS account to run the same command. Is your `ap-south-1a` the same `ZoneId` as theirs?

> Remember: **AZ Name** = the label on your cinema ticket (shuffled per account). **AZ ID** = the real hall number (same for everyone).

Shortcut: `bash scripts/az-name-vs-id.sh`

## Task 3: Count AZs in a few Regions

```bash
for r in us-east-1 ap-south-1 eu-west-1; do
  n=$(aws ec2 describe-availability-zones --region "$r" \
      --filters Name=zone-type,Values=availability-zone \
      --query "length(AvailabilityZones)" --output text)
  echo "$r has $n AZs"
done
```

**Look for:** every Region has **at least 3**. Some (like `us-east-1`) have more.

## Task 4: Find Local Zones and Wavelength Zones

```bash
# Local Zones that belong to us-west-2 (Oregon)
aws ec2 describe-availability-zones --region us-west-2 --all-availability-zones \
  --filters Name=zone-type,Values=local-zone \
  --query "AvailabilityZones[].[ZoneName,GroupName,ParentZoneName,OptInStatus]" \
  --output table

# Wavelength Zones that belong to us-east-1 (N. Virginia)
aws ec2 describe-availability-zones --region us-east-1 --all-availability-zones \
  --filters Name=zone-type,Values=wavelength-zone \
  --query "AvailabilityZones[].[ZoneName,GroupName,OptInStatus]" \
  --output table
```

**Look for:**
- Local Zone names include a **city code**, e.g. `us-west-2-lax-1a` (Los Angeles).
- Wavelength Zone names include the **carrier city**, e.g. `us-east-1-wl1-bos-wlz-1` (Boston).
- `ParentZoneName` shows which normal AZ "manages" the Local Zone.
- `OptInStatus` is `not-opted-in` by default. You must opt in before using them (we do not opt in today).

Try your own Region too. Not every Region has Local or Wavelength Zones yet; an empty table is a valid answer.

## Task 5: Measure latency to Regions (the "L" in LDDPS)

```bash
python3 scripts/region_latency.py
```

The script times a secure connection to each Region's public endpoint and prints the fastest first. Run it from your **laptop** for a realistic result (CloudShell runs inside an AWS Region, so it will always favour its own).

## Task 6: Global vs Regional, proven by the CLI

```bash
# IAM is global: same answer from any Region
aws iam list-users --region us-east-1 --query "length(Users)"
aws iam list-users --region ap-south-1 --query "length(Users)"

# EC2 is regional: each Region has its own (likely empty) list
aws ec2 describe-instances --region us-east-1 --query "length(Reservations)"
aws ec2 describe-instances --region ap-south-1 --query "length(Reservations)"
```

## What you learned
| Command | Concept |
|---|---|
| `describe-regions --all-regions` | Regions and opt-in Regions |
| `describe-availability-zones` | AZ Name vs AZ ID |
| `--all-availability-zones` + `zone-type` filter | Local Zones and Wavelength Zones |
| `region_latency.py` | Choosing a Region for latency |
| `iam` vs `ec2` across Regions | Global vs Regional services |

Now test yourself: [quiz.md](quiz.md)
