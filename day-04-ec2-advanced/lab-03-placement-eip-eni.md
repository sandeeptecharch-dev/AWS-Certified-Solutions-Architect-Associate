# Lab 3: Parking, number plates and SIM cards (placement groups, Elastic IP, ENI)

> **City analogy:** You tell the garage **how to park** your cars (Huddle, Scatter, Rows), watch a car's normal address **change** when it's parked and collected, bolt on a **personalised number plate** that never changes (Elastic IP), then pull a **SIM card** (ENI) out of a broken car and slot it into a spare one in the same district, numbers and all.

**Time:** 35 minutes · **Cost:** two or three `t3.micro` (free tier eligible in most accounts) for about 30 minutes, one Elastic IP (about 0.5 US cent an hour). Placement groups and ENIs are free · **Where:** EC2 console + CloudShell

> These steps and scripts were written against the AWS documentation but **not run against a real account**.

## Part A: How the garage parks your cars

### Step 1: Create the three placement groups

```bash
cd day-04-ec2-advanced/scripts
bash placement-groups.sh
```

| Group | Strategy | Hook |
|---|---|---|
| `city-pg-cluster` | cluster | **Huddle**: one AZ, close together, fastest network |
| `city-pg-spread` | spread | **Scatter**: each car on different hardware, max 7 per AZ |
| `city-pg-partition` | partition (3) | **Rows**: groups of cars, each row on its own racks |

In the console: **EC2** → **Network & Security** → **Placement Groups**. Open **Create placement group** and look at the **Strategy** list and the **Spread level** option (rack, or host for Outposts). Cancel.

### Step 2: Scatter two cars

```bash
NAME=city-spread-1 PLACEMENT_GROUP=city-pg-spread bash launch-lab-cars.sh
NAME=city-spread-2 PLACEMENT_GROUP=city-pg-spread AZ_INDEX=1 bash launch-lab-cars.sh
bash placement-groups.sh where
```

Both are in `city-pg-spread`, and the second is in another AZ: **spread groups can span AZs**. AWS guarantees they're on **different racks**.

> Why not test the cluster group? It's built for big, network-heavy types (`c7gn`, `c7i`, `hpc7g`), launched **together, same type**. With a `t3.micro` it would show nothing useful. Just remember: **HPC, low latency, one AZ = cluster** (+ **EFA** for MPI).

### Step 3: Spread limit thought experiment
You need 15 critical instances in a spread group in **one** AZ. Does it work? (No: **7 running instances per AZ** per spread group. Use 3 AZs, or a partition group.)

**Terminate** `city-spread-1` and `city-spread-2` now (console, or keep them for `cleanup.sh`).

## Part B: The address that changes, and the plate that doesn't

### Step 4: Watch the public IP change
1. Console → `city-car-a` → note **Public IPv4 address** (for example `3.85.10.20`) and **Private IPv4**.
2. **Instance state** → **Stop**, wait, then **Start**.
3. Note the new **Public IPv4**: it changed. The **private IP stayed** the same.

### Step 5: Bolt on a personalised plate (console)
1. **Network & Security** → **Elastic IPs** → **Allocate Elastic IP address** → Amazon's pool → tag `Project` = `day04-city`, `Name` = `test-plate` → **Allocate**.
2. Select it → **Actions** → **Associate Elastic IP address** → **Instance** = `city-car-a` → **Associate**.
3. The instance's **Public IPv4** is now the EIP. **Stop** and **Start** again: the EIP **stays**.
4. **Disassociate** it. Now it's in the drawer. Run:

```bash
python3 eip_audit.py
```
It flags `test-plate` as **IN THE DRAWER** with its monthly cost. Every public IPv4, attached or not, costs about 0.5 US cent an hour.

5. **Actions** → **Release Elastic IP addresses** → release `test-plate`. You'll get a different one next time: released means gone.

## Part C: SIM card failover (ENI)

### Step 6: Launch a spare car in the SAME AZ

```bash
NAME=city-car-b bash launch-lab-cars.sh       # AZ_INDEX=0, same AZ as city-car-a
```

### Step 7: Make a SIM card with a plate on it

```bash
bash eip-eni-failover.sh setup
bash eip-eni-failover.sh show
```

This creates ENI `city-sim` in `city-car-a`'s subnet, puts a new Elastic IP `city-plate` on it, and attaches it to `city-car-a` as a **second** network card (`eth1`, device index 1).

In the console: `city-car-a` → **Networking** tab: two network interfaces, two private IPs. Open **Network Interfaces**, select `city-sim`: see its **MAC address**, **private IP**, **EIP**, **security group**, **AZ**.

On `city-car-a` (Instance Connect):

```bash
ip -br addr                                   # ens5 = primary, ens6 = the SIM card
cat /sys/class/net/ens6/address               # its MAC address: write it down
```

### Step 8: Car A breaks down: move the SIM

```bash
bash eip-eni-failover.sh failover
bash eip-eni-failover.sh show
```

The ENI is now on `city-car-b`, with the **same private IP, same MAC, same Elastic IP**. Connect to `city-car-b` and check `ip -br addr` and the MAC: identical.

> This is the classic **ENI failover** pattern: software licensed to a MAC, or a client that only knows one IP, keeps working on the standby server.

### Step 9: Try the impossible
Console → **Network Interfaces** → `city-sim` → **Actions** → **Attach**. Look at the instance list: `city-car-c` (other AZ) **isn't there**. ENIs are **AZ-bound**, just like EBS volumes.

### Step 10: Can you detach the primary SIM?
Select `city-car-b`'s **primary** interface (device index 0) → **Actions** → **Detach**: greyed out. The primary ENI lives and dies with the instance.

## Part D: How many SIM slots does each car have?

```bash
aws ec2 describe-instance-types --instance-types t3.micro m7i.large c7gn.16xlarge \
  --query "InstanceTypes[].{Type:InstanceType,MaxENIs:NetworkInfo.MaximumNetworkInterfaces,IPsPerENI:NetworkInfo.Ipv4AddressesPerInterface,Network:NetworkInfo.NetworkPerformance,EFA:NetworkInfo.EfaSupported}" --output table
```
Bigger cars, more SIM slots and faster networks. Only some big types support **EFA**.

## Keep for Lab 4
You can terminate `city-car-b` and `city-car-c` now. Keep `city-car-a` for Lab 4 Part C. The EIP and ENI are released and deleted by `cleanup.sh`, but they cost money while they exist: run cleanup the same day.

## Reflect
- Which placement group for: a Kafka cluster of 60 brokers; 4 domain controllers that must never fail together; a weather model using MPI? (Partition, spread, cluster + EFA.)
- What changed on stop/start: public IP, private IP, EIP? (Only the auto-assigned public IP.)
- Why do architects avoid Elastic IPs? (Fragile, costs money; prefer DNS names and load balancers.)
- What travels with an ENI when you move it? What stops you moving it to another AZ?

---

**Day 4 reading path:** ← [Step 3: Lab 2](lab-02-instance-store-and-efs.md) · [Overview](README.md) · [Step 5: Lab 4](lab-04-hibernate-nitro-imds.md) →
