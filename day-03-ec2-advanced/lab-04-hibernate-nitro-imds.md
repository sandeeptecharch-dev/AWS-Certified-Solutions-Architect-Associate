# Lab 4: Pause the car, look under the bonnet, lock the info screen (hibernate, Nitro, IMDSv2)

> **City analogy:** You **pause** a car with the engine warm (hibernate), so the cabin is exactly as you left it when you come back. Then you look **under the bonnet** at the chassis (Nitro) and count the cylinders (vCPUs, cores, threads). Last, you make sure every car's **dashboard info screen** asks for a **PIN** (IMDSv2) and then return every car to the garage.

**Time:** 35 minutes · **Cost:** a `t3.micro` (free tier eligible in most accounts) with a 10 GiB encrypted gp3 root for about 30 minutes, then **clean up everything** · **Where:** EC2 console + CloudShell

> These steps and scripts were written against the AWS documentation but **not run against a real account**.

## Part A: Hibernate vs stop

### Step 1: Launch a car that can hibernate

```bash
cd day-04-ec2-advanced/scripts
bash hibernate-demo.sh launch           # city-sleeper, hibernation ON, encrypted 10 GiB gp3 root
bash hibernate-demo.sh check
```

The `check` table should say **Hibernation: True** and the root volume **Encrypted: True**. Three prerequisites, all set **at launch**:

| Prerequisite | Why |
|---|---|
| Hibernation **enabled at launch** | Can't be turned on later |
| Root = **EBS, encrypted** | RAM (with passwords, keys) is written to it |
| Root **big enough** for OS + RAM | `t3.micro` has 1 GiB RAM, 10 GiB root is plenty. Linux RAM must be **< 150 GiB** |

> In the console the same switch is **Advanced details** → **Stop - Hibernate behavior: Enable**. The wizard warns you if the root volume isn't encrypted.

### Step 2: Put something in memory
Wait **3-5 minutes** after launch (the hibernation agent sets up swap space first). Connect to `city-sleeper`:

```bash
echo "in RAM since $(date -u +%H:%M:%S)" > /dev/shm/note.txt   # /dev/shm lives in memory only
uptime -p                                                       # e.g. "up 4 minutes"
sleep 100000 &                                                  # a running process
echo "PID $!"
```

### Step 3: Hibernate, then start

```bash
bash hibernate-demo.sh hibernate        # stop --hibernate, prints how long it took
bash hibernate-demo.sh start
```

Reconnect:

```bash
uptime -p                               # keeps counting: the OS never shut down
cat /dev/shm/note.txt                   # still there
pgrep -a sleep                          # same PID still running
```

> If `hibernate` fails with a message that the instance isn't ready to hibernate, wait a few minutes and run it again.

### Step 4: Now a normal stop

```bash
bash hibernate-demo.sh stop
bash hibernate-demo.sh start
```

Reconnect: `uptime -p` says **up 1 minute**, `/dev/shm/note.txt` is **gone**, no `sleep` process. RAM was lost.

| | Stop | Hibernate |
|---|---|---|
| RAM | Lost | Saved to **root EBS**, restored |
| Next boot | Full OS boot, apps restart, caches cold | Resume: processes and caches **warm** |
| Compute charge while stopped | None | None (you pay EBS only) |
| Instance store | Lost | Lost |

**Exam cue:** "long-running in-memory state", "app takes 20 minutes to warm its cache after a restart" → **hibernate**.

## Part B: Under the bonnet (Nitro, vCPUs, CPU options)

### Step 5: Compare chassis and cylinders

```bash
bash cpu-nitro.sh
```

Read the table:
- `t2.micro` → **Hypervisor: xen** (old chassis). `t3.micro` and everything newer → **nitro**.
- `m7i.xlarge` → 4 vCPU = **2 cores × 2 threads** (Intel Hyper-Threading).
- `m7g.xlarge` (Graviton) and `m7a.xlarge` (AMD 7th gen) → 4 vCPU = **4 cores × 1 thread**.
- `m6id.large` → has **InstanceStoreGB** (the glovebox from Lab 2).

### Step 6: CPU options for licensing (read only)
A database licensed **per core** needs the memory of an `r7i.4xlarge` (16 vCPU, 128 GiB) but only 4 cores of licence:

```bash
aws ec2 describe-instance-types --instance-types r7i.4xlarge \
  --query "InstanceTypes[0].VCpuInfo" --output json
```
`ValidCores` and `ValidThreadsPerCore` show what you could launch with, for example `--cpu-options CoreCount=4,ThreadsPerCore=1`: same memory, 4 vCPUs, a quarter of the per-core licence. You still pay the **full instance price**: this saves on the **licence**, not on EC2.

In the launch wizard this is **Advanced details** → **CPU options** → **Specify CPU options**. Have a look, don't launch.

## Part C: The info screen needs a PIN (IMDSv2)

### Step 7: See the difference from inside a car
Connect to `city-car-a` (or `city-sleeper`):

```bash
curl -s -o /dev/null -w "v1 (no token): HTTP %{http_code}\n" http://169.254.169.254/latest/meta-data/
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-type ; echo
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/tags/instance/Name ; echo
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone ; echo
```

The first line gives **401**: no token, no answer. Our launcher set **HttpTokens=required**. The **tags** path works because it also enabled **instance tags in metadata**.

### Step 8: Report and enforce

```bash
bash imds-check.sh                      # every instance: Tokens required/optional, hop limit
bash imds-check.sh enforce              # require IMDSv2 on Day 4 lab cars only
bash imds-check.sh account              # the Region's account-level defaults
```

If you own the account, consider setting the **account default** so every new instance in the Region is v2-only:
`aws ec2 modify-instance-metadata-defaults --http-tokens required --http-put-response-hop-limit 2`
(**Hop limit 2** lets containers on the instance reach IMDS.)

> **Exam cue:** "prevent SSRF from stealing instance role credentials" → **IMDSv2 required**. "Find instances still using v1" → CloudWatch metric **MetadataNoToken**. "Block launches without v2 across the organisation" → **SCP** on `ec2:MetadataHttpTokens`.

## Part D: Return everything to the garage

### Step 9: Clean up

```bash
bash cleanup.sh
```

It releases Elastic IPs, deletes the extra ENI, terminates every Day 4 car, deletes volumes and snapshots, deletes EFS mount targets and the file system, the placement groups and the `city-*` security groups. If you copied a snapshot to another Region in Lab 1:

```bash
REGION=eu-west-1 bash cleanup.sh
```

Then, by hand:
- **Recycle Bin** → delete the `city-shredder-tray` rule (Lab 1). Deleted snapshots in the bin are removed when their retention ends.
- Check the console: **Instances**, **Volumes**, **Snapshots**, **Elastic IPs**, **Network Interfaces**, **EFS**, **Placement Groups**: nothing tagged `day04-city` left.
- Run `python3 eip_audit.py` and `python3 ebs_report.py` one last time.

## Reflect
- Name the 4 hibernate prerequisites. Which one can't be fixed after launch?
- `m7i.xlarge` and `m7g.xlarge` both say 4 vCPU. What's different underneath?
- What does a 401 from `169.254.169.254` tell you? How would an attacker with an SSRF bug be stopped by it?

---

**Day 4 reading path:** ← [Step 4: Lab 3](lab-03-placement-eip-eni.md) · [Overview](README.md) · [Step 6: Quiz](quiz.md) →
