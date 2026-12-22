# 4.1.2 Storage classes & lifecycle: front shelves, back room and the cold store

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [4.1.1 S3 fundamentals](../01-s3-fundamentals/notes.md) |
| **Estimated cost** | Reading: free. Lab: lifecycle rules are free to create; 💰 transitions cost **$0.01 per 1,000 objects** (to Standard-IA) up to **$0.07 per 1,000** (to Deep Archive). The lab moves a handful of objects: **< $0.01** |
| **Learning outcomes** | Pick the right storage class for each kind of ShopFast data, read the hidden costs (minimum duration, minimum size, retrieval fees), write lifecycle rules that move and delete data, and decide when Intelligent-Tiering beats hand-written rules |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `s3_cost_calc.py selftest`). It has not been run on a live AWS account.
>
> 💲 Prices: Mumbai (`ap-south-1`) from the AWS Price List API, December 2026. Check the [S3 pricing page](https://aws.amazon.com/s3/pricing/) before you quote them.

---

## 1. 🎯 Why this matters

> ShopFast's S3 bill reached **$9,800/month**. The FinOps review found that **72 %** of it was ALB, CloudFront and VPC Flow Logs, all in **S3 Standard**, some 3 years old. Nobody had read them after 30 days.
> One lifecycle rule (Standard → Standard-IA at 30 days → Glacier Instant Retrieval at 90 → Deep Archive at 180 → delete at 7 years) cut the log storage cost by **about 85 %**.
> A second mistake surfaced too: an engineer had moved **tiny 4 KB thumbnails** to Standard-IA "to save money". Each was billed as **128 KB**. The bill went **up**.

---

## 2. 🧠 Simple analogy

The warehouse has different **shelves**, priced by how fast you can grab a box:

| Warehouse shelf | S3 storage class |
|---|---|
| 🟧 Front shelves next to the door: grab instantly, highest rent | **S3 Standard** |
| 🤖 A smart robot that moves boxes nobody touched to cheaper shelves, and back when someone asks | **S3 Intelligent-Tiering** |
| 📦 Back room: still instant, cheaper rent, but a **fee every time** you fetch a box | **Standard-IA** (Infrequent Access) |
| 🏚️ Back room in **one** building only: cheaper, but lost if that building burns | **One Zone-IA** |
| 🧊 Basement vault: instant, very cheap rent, higher fetch fee | **Glacier Instant Retrieval** |
| 🚚 Cold store outside town: fetch in minutes to hours | **Glacier Flexible Retrieval** |
| 🏔️ Mountain archive: fetch in 12–48 hours, almost free rent | **Glacier Deep Archive** |
| 📋 The **housekeeping rulebook**: "after 30 days, move to the back room; after 7 years, shred" | **Lifecycle rules** |

---

## 3. 🔍 Concept explained

### 🟢 Basic: the classes (Mumbai prices)

| Class | Storage $/GB-month | Retrieval fee | Min. duration | Min. billable size | AZs | Availability (design) | First byte |
|---|---|---|---|---|---|---|---|
| **Standard** | **0.025** | none | none | none | ≥ 3 | 99.99 % | ms |
| **Intelligent-Tiering** | 0.025 → 0.0138 → 0.005 (auto) + **$0.0025 per 1,000 objects** monitoring | none | none | objects < 128 KB not monitored (stay frequent tier, no fee) | ≥ 3 | 99.9 % | ms |
| **Standard-IA** | **0.0138** | **$0.01/GB** | 30 days | 128 KB | ≥ 3 | 99.9 % | ms |
| **One Zone-IA** | **0.011** | $0.01/GB | 30 days | 128 KB | **1** | 99.5 % | ms |
| **Glacier Instant Retrieval** | **0.005** | **$0.03/GB** | 90 days | 128 KB | ≥ 3 | 99.9 % | ms |
| **Glacier Flexible Retrieval** | **0.0045** | Expedited $0.036/GB · Standard $0.012/GB · Bulk free | 90 days | 40 KB overhead | ≥ 3 | 99.99 % | 1–5 min / 3–5 h / 5–12 h |
| **Glacier Deep Archive** | **~0.002** | Standard $0.024/GB · Bulk $0.005/GB | **180 days** | 40 KB overhead | ≥ 3 | 99.99 % | 12 h / 48 h |
| **Express One Zone** (directory bucket) | 0.124 | tiny per-GB fees | none | none | **1** | 99.95 % | single-digit ms |

- **All classes** (except One Zone ones) have the same **11 nines durability**. Cheaper does not mean "less safe", it means "slower or pricier to read".
- **Minimum duration:** delete or move an object in Standard-IA after 10 days and you still pay **30 days**.
- **Minimum billable size:** a 4 KB object in Standard-IA is billed as **128 KB**.
- **Glacier Flexible and Deep Archive objects can't be read directly.** You first **restore** them (a temporary copy), then GET.

### 🟡 Intermediate: lifecycle rules

A **lifecycle configuration** is up to 1,000 rules on a bucket. Each rule has a **filter** (prefix, tags, object size) and **actions**:

| Action | Meaning | ShopFast example |
|---|---|---|
| **Transition** | Move current versions to another class after N days | `logs/` → Standard-IA at 30 days |
| **Expiration** | Delete current versions after N days (adds a delete marker if versioned) | Delete `logs/` after 2,555 days (7 years) |
| **NoncurrentVersionTransition / Expiration** | Same, for **old versions** (versioned buckets) | Keep 3 old versions of `images/`, delete older ones after 30 days |
| **AbortIncompleteMultipartUpload** | Delete parts of unfinished uploads | 7 days, on **every** bucket |
| **ExpiredObjectDeleteMarker** | Remove delete markers with no versions left behind | Keeps LIST fast |

- **The waterfall:** lifecycle only moves **down**: Standard → Intelligent-Tiering / Standard-IA / One Zone-IA → Glacier IR → Glacier Flexible → Deep Archive. To go back up you copy the object.
- **Minimums for transitions:** objects must stay **30 days in Standard** before moving to Standard-IA or One Zone-IA by lifecycle.
- **Small objects:** by default lifecycle **does not transition objects smaller than 128 KB** (it would cost more). You can override with an object-size filter, but think twice.
- Lifecycle runs **once a day** (asynchronously). Billing changes as soon as an object qualifies, even if the move happens later.
- **Transition requests cost money** per 1,000 objects. Millions of small objects → the transition fee can be larger than the saving.

### 🔴 Advanced: Intelligent-Tiering and restores

- **S3 Intelligent-Tiering** moves each object for you:
  - **Frequent Access** → after **30 days** with no access → **Infrequent Access** (−45 %) → after **90 days** → **Archive Instant Access** (−80 %).
  - Optional, opt-in tiers: **Archive Access** (90–730 days, like Glacier Flexible) and **Deep Archive Access** (180–730 days). Opt in only if apps can wait hours.
  - Access brings the object back to Frequent automatically. **No retrieval fees**, no minimum duration.
  - Cost: $0.0025 per 1,000 monitored objects per month. Objects < 128 KB are not monitored and not charged that fee.
  - **New (November 2026):** you can set Intelligent-Tiering as a bucket's **default storage class**, so uploads without `--storage-class` land there.
- **Restore from Glacier Flexible / Deep Archive:**
  - `aws s3api restore-object --restore-request Days=3,GlacierJobParameters={Tier=Bulk}` creates a temporary copy for 3 days (you pay for the copy in Standard while it exists).
  - Watch completion with an **S3 event** (`s3:ObjectRestore:Completed`) instead of polling.
  - **Provisioned capacity units** guarantee Expedited retrievals during peaks (rarely needed).
- **Storage Class Analysis** watches a prefix for 30+ days and tells you when objects become infrequently accessed. Use it before writing rules for data with unknown patterns.
- **Rule of thumb for Standard-IA vs Intelligent-Tiering:** known pattern ("read for 30 days, then almost never") → lifecycle rule. Unknown or changing pattern → Intelligent-Tiering.

---

## 4. 🗺️ Architecture diagram

### 4a. ShopFast data on its shelves

```mermaid
flowchart LR
  subgraph Hot["Read every second"]
    W["shopfast-web<br/>Standard"]
    IMG["images/products<br/>Intelligent-Tiering"]
  end
  subgraph Warm["Read sometimes"]
    INV["invoices/ (last 90 days)<br/>Standard → Standard-IA at 30 d"]
  end
  subgraph Cold["Kept for audit"]
    INVO["invoices/ older than 1 year<br/>Glacier Instant Retrieval"]
    LOG["logs/ older than 180 d<br/>Deep Archive → delete at 7 y"]
  end
  W -.->|never moves| W
  INV -->|lifecycle| INVO
```

### 4b. The `logs/` lifecycle waterfall

```
 day 0            day 30              day 90                   day 180                 day 2555 (7 y)
  │ Standard      │ Standard-IA       │ Glacier Instant Ret.   │ Glacier Deep Archive  │ ✂ expire (delete)
  │ $0.025/GB     │ $0.0138/GB        │ $0.005/GB              │ ~$0.002/GB            │
  └──────────────►└──────────────────►└───────────────────────►└──────────────────────►┘
  + AbortIncompleteMultipartUpload after 7 days · + delete noncurrent versions after 30 days
```

---

## 5. ⚖️ When to use / when NOT to use

| Data (ShopFast) | Best class | Avoid | Why |
|---|---|---|---|
| Website JS/CSS behind CloudFront | **Standard** | IA classes | Read constantly; IA retrieval fees add up |
| Product images (some hot, most rarely viewed) | **Intelligent-Tiering** | Standard-IA by rule | Unknown pattern per image; no retrieval fee |
| Thumbnails < 128 KB | **Standard** | IA / Glacier IR | 128 KB minimum billable size |
| Invoices: read in first month, then for disputes | **Standard → Standard-IA (30 d) → Glacier IR (365 d)** | Deep Archive | A customer may ask for a 2-year-old invoice **now** |
| Logs kept 7 years for audit | **Standard → IA → Glacier IR → Deep Archive** | Keeping in Standard | 12–48 h restore is fine for auditors |
| Re-creatable data (image resizes, build artifacts) | **One Zone-IA** | One Zone for originals | Loss of one AZ = data gone; OK only if you can rebuild |
| ML training data read hard for a few hours | **Express One Zone** | Standard | Lower latency, higher request rate, single AZ |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. Bucket → **Management → Create lifecycle rule**. Name `logs-waterfall`, prefix `logs/`.
2. Tick **Transition current versions**: Standard-IA at 30 days, Glacier Instant Retrieval at 90, Glacier Deep Archive at 180.
3. Tick **Expire current versions** at 2555 days, **Permanently delete noncurrent versions** at 30 days, **Delete incomplete multipart uploads** at 7 days.
4. Read the timeline the console draws. Save.
5. Bucket → **Properties → Intelligent-Tiering Archive configurations** (optional) for `images/` if apps can wait hours.

### 6b. AWS CLI 🟡

```bash
# Upload straight into a cheaper class (no need to wait for lifecycle)
aws s3 cp invoice-1042.pdf s3://<BUCKET>/invoices/2026/12/invoice-1042.pdf --storage-class STANDARD_IA
# Expected: upload: ./invoice-1042.pdf to s3://<BUCKET>/invoices/2026/12/invoice-1042.pdf

# Apply the lifecycle rules from a JSON file
aws s3api put-bucket-lifecycle-configuration --bucket <BUCKET> --lifecycle-configuration file://lifecycle.json
# Expected: {"TransitionDefaultMinimumObjectSize": "all_storage_classes_128K"}

# Read the rules back
aws s3api get-bucket-lifecycle-configuration --bucket <BUCKET> --query 'Rules[].[ID,Status,Filter.Prefix]' --output table
# Expected: rows for logs-waterfall, invoices-tiering, images-noncurrent, abort-mpu

# Which storage class is each object in?
aws s3api list-objects-v2 --bucket <BUCKET> --prefix invoices/ --query 'Contents[].[Key,StorageClass,Size]' --output table
# Expected: invoices/2026/12/invoice-1042.pdf | STANDARD_IA | 48213

# Restore an archived object for 3 days with the cheapest tier
aws s3api restore-object --bucket <BUCKET> --key logs/2024/01/alb.log.gz \
  --restore-request '{"Days":3,"GlacierJobParameters":{"Tier":"Bulk"}}'
# Expected: no output; head-object then shows "Restore": "ongoing-request=\"true\""
```

Files: [code/cli/lifecycle.json](code/cli/lifecycle.json), [code/cli/lifecycle-lab.sh](code/cli/lifecycle-lab.sh). Helper: [code/cli/s3_cost_calc.py](code/cli/s3_cost_calc.py) compares classes for a workload (size, object count, reads, months kept), offline.

```bash
python3 code/cli/s3_cost_calc.py --gb 2000 --objects 4000000 --reads-gb 20 --months 12
# Expected: a table; Standard ≈ $600/year, Glacier IR ≈ $127, and a warning that Deep Archive needs 12-48 h
```

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) adds to a logs bucket: the logs waterfall, an invoices rule, noncurrent-version cleanup, abort-multipart, and an **Intelligent-Tiering** archive configuration for `images/`.

```hcl
rule {
  id     = "logs-waterfall"
  status = "Enabled"
  filter { prefix = "logs/" }

  transition {
    days          = 30
    storage_class = "STANDARD_IA"
  }
  transition {
    days          = 90
    storage_class = "GLACIER_IR"
  }
  transition {
    days          = 180
    storage_class = "DEEP_ARCHIVE"
  }
  expiration {
    days = 2555 # 7 years
  }
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Lifecycle `Expiration` is a **delete**. Review rules like code (pull request + `terraform plan`). A wrong prefix (`""` instead of `logs/`) expires the whole bucket.
- For legal holds or audit logs, combine with **Object Lock** ([4.1.4](../04-versioning-replication/notes.md)): lifecycle can't delete locked versions.

### 📈 Scalability & HA
- One Zone-IA and Express One Zone keep data in **one AZ**: only for data you can recreate.
- Glacier classes still store data across ≥ 3 AZs. "Cold" ≠ "fragile".

### 👀 Monitoring & alerts
- **Cost Explorer** grouped by usage type (`TimedStorage-ByteHrs`, `TimedStorage-SIA-ByteHrs`, `Requests-Tier3`) shows which class costs what.
- **S3 Storage Lens**: bytes per storage class per bucket; alert when Standard grows faster than expected.
- **Storage Class Analysis** on new prefixes before writing rules.

### 💰 Cost
- Logs example (10 TB/month new logs, kept 7 years): all in Standard → after a year ~120 TB × $0.025 = **$3,000/month**. With the waterfall → most data at ~$0.002 → **under $450/month** at the same point.
- Watch **transition request** fees with tiny objects: 100 million 4 KB objects × $0.01/1,000 = **$1,000** just to move them. Combine small files (e.g. Firehose buffering) first.
- **Retrieval fees** surprise analytics teams: a weekly Athena scan of Standard-IA data pays $0.01/GB each time.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Moving small objects (< 128 KB) to IA / Glacier IR | Bill goes up (128 KB minimum) | Keep in Standard / Intelligent-Tiering |
| Deleting IA objects after 10 days | Billed 30 days anyway (90 / 180 for Glacier) | Match class to real retention |
| Deep Archive for data customers may need today | 12–48 h wait, angry customer | Glacier Instant Retrieval |
| Lifecycle rule with an empty prefix and Expiration | Whole bucket deleted over time | Always filter; review with `plan` |
| Versioned bucket with only current-version rules | Old versions pile up forever, bill grows | Add `NoncurrentVersionExpiration` |
| Expecting lifecycle to run instantly | "It didn't move!" | Runs daily, asynchronously |
| Opting into Intelligent-Tiering **Archive Access** tiers for app data | App GET fails (`InvalidObjectState`) until restore | Only Archive Instant (default) for app data |

---

## 9. 🧪 Practice lab

[Lab 1 (Easy), part 2](../labs.md#-lab-1-easy-build-shopfasts-first-bucket-and-pay-less-for-old-files) applies `lifecycle.json` to the lab bucket, uploads objects into different classes, and uses `s3_cost_calc.py` to price ShopFast's logs. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **Logs must be kept 7 years, are read only in an audit, and a 24-hour wait is OK. Cheapest design?** Lifecycle: Standard → (IA) → **Glacier Deep Archive**, expire at 2,555 days.
2. **Product images: some are viewed thousands of times a day, most almost never, and you can't predict which. Class?** **S3 Intelligent-Tiering**: automatic, no retrieval fees.
3. **A team moved 50 million 2 KB JSON files to Standard-IA and the bill went up. Why?** 128 KB **minimum billable size** per object + transition fees. Keep them in Standard (or batch them into bigger files).
4. **Data must be retrievable in milliseconds, is read once a quarter, and kept 5 years. Class?** **Glacier Instant Retrieval** (ms access, cheapest instant class; 90-day minimum).
5. **Thumbnails generated from originals can be recreated anytime. Cheapest resilient-enough option?** **One Zone-IA** (if > 128 KB) or Standard; the originals stay in a multi-AZ class.

---

## 11. 📝 Cheat sheet

- Instant classes: Standard · Intelligent-Tiering · Standard-IA · One Zone-IA · Glacier IR. Restore first: Glacier Flexible (min–h) · Deep Archive (12–48 h).
- Minimum duration: IA **30 d** · Glacier IR / Flexible **90 d** · Deep Archive **180 d**. Minimum size: **128 KB** (IA, Glacier IR).
- Lifecycle: transition / expiration / noncurrent / abort-MPU / expired delete markers; runs daily; moves only down.
- Mumbai $/GB-month: 0.025 · 0.0138 · 0.011 · 0.005 · 0.0045 · ~0.002.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [4.1.3 Security & encryption](../03-security-encryption/notes.md): who may open the warehouse gate.
