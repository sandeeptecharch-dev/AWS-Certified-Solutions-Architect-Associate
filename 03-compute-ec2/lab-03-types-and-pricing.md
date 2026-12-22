# Lab 3: Pick the right car and the right way to pay (instance types and purchasing options)

> **City analogy:** At the rental desk you choose two things. **Which car** (hatchback, sports car, removal truck, cargo van, race car) and **how you pay**: taxi meter, monthly pledge, long lease, cheap standby car, the whole garage, or a booked parking spot.

**Time:** 25 minutes · **Cost:** free. Everything is read-only, nothing is launched (Part D is an optional Spot launch of about 1 US cent) · **Where:** CloudShell + EC2 console

> These steps and scripts were written against the AWS documentation but **not run against a real account**.

## Part A: Read the car brochure

### Step 1: Decode names first (no AWS needed)
Fill in the table, then check with the box below.

| Name | Family | Generation | Extra letters | Size |
|---|---|---|---|---|
| `t3.micro` | | | | |
| `m7g.large` | | | | |
| `c7i.2xlarge` | | | | |
| `r6id.4xlarge` | | | | |

<details><summary>Answer</summary>

| Name | Family | Generation | Extra letters | Size |
|---|---|---|---|---|
| `t3.micro` | T burstable | 3 | none | micro |
| `m7g.large` | M general | 7 | g = Graviton (ARM) | large |
| `c7i.2xlarge` | C compute | 7 | i = Intel | 2xlarge (8 vCPU) |
| `r6id.4xlarge` | R memory | 6 | i = Intel, d = local NVMe instance store | 4xlarge (16 vCPU) |
</details>

### Step 2: Compare models with the CLI

```bash
cd day-03-ec2/scripts
bash instance-types.sh
```

You get one line per type: vCPU, memory, architecture, burstable, free tier eligible, network. Look at the pattern:
- `m7i.large` and `m7g.large`: same vCPU and memory, **different architecture** (x86_64 vs arm64).
- `r7i.large` has **twice the memory** of `m7i.large` with the same vCPU. That is the "removal truck".
- `c7i.large` has **half the memory** of `m7i.large`. That is the "sports car".

```bash
bash instance-types.sh --free-tier      # which types are free tier eligible in YOUR account
bash instance-types.sh m7i.large m7i.xlarge m7i.2xlarge   # each size doubles
```

### Step 3: Instance Type Explorer in the console
**EC2** → **Instance types** (left menu). Filter **Burstable performance supported = true**, then **Free tier eligible = true**. Click `t3.micro` and find its **baseline performance per vCPU** and **CPU credits earned per hour**.

## Part B: Compare prices (console, read-only)

### Step 4: On-Demand price
Open the public **EC2 On-Demand pricing** page (aws.amazon.com/ec2/pricing/on-demand), pick your Region and Linux. Write down the hourly price for `m7i.large` and `m7g.large`.

> Typical result: the Graviton (`g`) one is about **15% to 20% cheaper per hour** for the same vCPU and memory, and often faster for the same work.

### Step 5: Spot price right now

```bash
python3 spot_prices.py --types m7i.large m7g.large c7i.large
python3 spot_prices.py --types m7i.large --on-demand <price-from-step-4>
```

You get the latest Spot price in **each AZ** and, with `--on-demand`, the % saving. Usually 50% to 90%. Prices differ by AZ.

Also open **EC2** → **Spot Requests** → **Pricing history** and the public **Spot Instance Advisor** page: it shows the **frequency of interruption** for each type. The cheapest AZ is not always the safest.

### Step 6: Savings Plans and RI price (read-only)
**Billing and Cost Management** → **Savings Plans** → **Purchase Savings Plans**. Choose **Compute** vs **EC2 Instance**, 1 or 3 years, No/Partial/All upfront, and watch the discount change. **Do not click Add to cart / Submit.** You can also check **Recommendations**: it shows what AWS would suggest from your usage (empty in a new account).

## Part C: Pick the purchasing option (paper exercise)

Hook: **Taxi, Pledge, Lease, Standby, Garage, Booking**. Choose one option for each case.

| # | Scenario |
|---|---|
| 1 | A company runs a payroll database 24/7 on `r7i.xlarge` and will for the next 3 years. No changes planned. |
| 2 | A team runs nightly video transcoding. Jobs can restart if a server disappears. Lowest cost wanted. |
| 3 | A start-up runs a steady web fleet but expects to move from x86 to Graviton and maybe to another Region next year. Also uses Lambda. |
| 4 | A one-off 3-day load test that must not be interrupted. |
| 5 | Software licensed per physical CPU socket must be moved to AWS. |
| 6 | A retailer must be sure it gets 20 `m7i.large` in `us-east-1a` for Black Friday weekend only. |
| 7 | Compliance says no other customer may share the physical server, but there is no licence requirement. |
| 8 | A CI pipeline runs hundreds of short, stateless build jobs a day. |

<details><summary>Answer</summary>

1. **Reserved Instance (Standard)** or **EC2 Instance Savings Plan**, 3 years. Lease.
2. **Spot** (Standby), ideally a **Spot Fleet** over several types and AZs.
3. **Compute Savings Plan** (Pledge): any family, Region, OS, and covers Lambda and Fargate.
4. **On-Demand** (Taxi).
5. **Dedicated Host** (Garage): you see sockets and cores, so BYOL works.
6. **On-Demand Capacity Reservation** (Booking) in `us-east-1a`. No discount on its own, you pay whether used or not.
7. **Dedicated Instance** (or Dedicated Host, but no need for host visibility).
8. **Spot**: short, stateless, can retry.
</details>

## Part D (optional): Ride a standby car

This launches a real Spot instance for a few minutes (about 1 US cent).

1. **EC2** → **Launch instances** → name `city-spot`, tag `Project` = `day03-city`, Amazon Linux 2023, `t3.micro`, no key pair, security group `city-web-sg`.
2. **Advanced details** → **Purchasing option** → tick **Spot instances**. Leave the max price empty (it defaults to the On-Demand price). Interruption behaviour: **Terminate**. Request type: **One-time**.
3. **Launch**. Then look at **Spot Requests**: one request in state `fulfilled`.
4. Open the instance: **Lifecycle** = `spot`.
5. **Terminate** it now. With a **one-time** request, nothing comes back. (With a **persistent** request you would have to **cancel the request first**, or a new car turns up.)

## Reflect
- Why is "cheapest AZ" not enough when choosing Spot?
- What does a Capacity Reservation give you that a Regional Reserved Instance does not?
- Which is more flexible: an EC2 Instance Savings Plan or a Compute Savings Plan? Which gives the bigger discount?

---

**Day 3 reading path:** ← [Step 3: Lab 2](lab-02-security-groups.md) · [Overview](README.md) · [Step 5: Lab 4](lab-04-golden-ami-and-sharing.md) →
