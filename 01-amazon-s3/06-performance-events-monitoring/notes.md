# 4.1.6 Performance, events & monitoring: a fast warehouse that rings a bell when a box arrives

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [4.1.1](../01-s3-fundamentals/notes.md)–[4.1.3](../03-security-encryption/notes.md); SQS and Lambda basics help (Module 07) |
| **Estimated cost** | Event notifications: **free** (you pay the target: SQS 1M requests/month free). EventBridge for S3 events: $1 per million custom events delivered. CloudWatch daily storage metrics: **free**; 💰 request metrics $0.30 per metric/month. Server access logs: free to deliver (pay storage). CloudTrail S3 data events: $0.10 per 100,000. Storage Lens: free tier (28 metrics); advanced $0.20 per million objects monitored. Transfer Acceleration: extra per-GB fee. Lab: **$0** |
| **Learning outcomes** | Design key names and clients for high request rates, speed up big uploads and global transfers, trigger processing with S3 event notifications or EventBridge, and watch buckets with CloudWatch, Storage Lens, access logs and CloudTrail |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `prefix_spread.py selftest`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> **Big sale, 9:00 PM.** 2,000 sellers uploaded new product photos in 10 minutes. The image resizer was a **cron job every 5 minutes** that **LISTed the whole bucket** (8 million keys). Each run took 7 minutes, runs overlapped, and new products showed "image coming soon" for 40 minutes.
> The fix: an **S3 event notification → SQS → Lambda** for every new object under `images/uploads/`. Resized images now appear in **~2 seconds**, and the LIST bill disappeared.
> Next morning the team also found out **why** the bucket returned `503 SlowDown` at 9:02 PM: every upload went to one prefix, `uploads/`.

---

## 2. 🧠 Simple analogy

| Warehouse | S3 |
|---|---|
| Each **aisle** has its own loading crew; more aisles = more boxes per second | **Prefix** partitions: 3,500 writes + 11,000 reads per second **each** |
| Splitting a sofa into flat-pack parts that several trucks deliver at once | **Multipart upload** (parallel parts) |
| Picking up only page 3 of a huge catalogue instead of the whole book | **Byte-range GET** |
| An express highway lane from a far city straight to the warehouse | **Transfer Acceleration** (via CloudFront edges) |
| A **doorbell** that rings at the packing desk when a box lands in aisle "uploads" | **S3 event notification** → SQS / SNS / Lambda |
| The **building's central control room** that hears every bell and routes it anywhere | **Amazon EventBridge** |
| The **gate register** (who came, what they took) | **Server access logs** / **CloudTrail data events** |
| The **monthly warehouse report**: shelves used, boxes per aisle, old stock | **S3 Storage Lens**, **S3 Inventory** |

---

## 3. 🔍 Concept explained

### 🟢 Basic: performance

- **Request rate per partitioned prefix:** **3,500** PUT/COPY/POST/DELETE and **11,000** GET/HEAD per second (GET doubled from 5,500 in November 2026). No limit on prefixes per bucket.
  - `images/products/1042/…`, `images/products/1043/…` are different prefixes. S3 **splits busy prefixes automatically**, but it takes time; a sudden spike can return **HTTP 503 SlowDown** first.
  - Design keys with **spread**: put a high-cardinality part (order ID, seller ID, hash) **early** in the key: `uploads/S-778/2026-12-20/front.jpg`, not `uploads/2026-12-20/…` for everyone.
- **Retries:** AWS SDKs retry 503/500 with exponential backoff. Keep retries on (standard or adaptive mode).
- **Big files:** **multipart upload** (parallel parts) and **byte-range GETs** (parallel download, or read just the part you need).
- **Same Region:** EC2/ECS in `ap-south-1` → bucket in `ap-south-1`, through the **gateway VPC endpoint** (free, lesson 2.8). Cross-Region access adds latency and transfer cost.

### 🟡 Intermediate: events

- **S3 Event Notifications** (configured on the bucket):
  - **Events:** `s3:ObjectCreated:*` (Put, Post, Copy, CompleteMultipartUpload), `s3:ObjectRemoved:*` (Delete, DeleteMarkerCreated), `s3:ObjectRestore:*`, `s3:Replication:*`, `s3:LifecycleExpiration:*`, `s3:LifecycleTransition`, `s3:IntelligentTiering`, `s3:ObjectTagging:*`, `s3:ObjectAcl:Put`.
  - **Filters:** key **prefix** and **suffix** (e.g. `images/uploads/` + `.jpg`).
  - **Destinations:** **SQS** standard queue (not FIFO), **SNS** topic, **Lambda** function. The target's resource policy must allow `s3.amazonaws.com` (with `aws:SourceArn` and `aws:SourceAccount`).
  - Delivery: usually **seconds**, **at least once** (rarely duplicated), ordering not guaranteed. Make consumers **idempotent** (use the object's `sequencer` / ETag / version ID).
  - Overlapping rules with the same event type and overlapping prefixes are **not allowed**.
- **Amazon EventBridge** (bucket setting `EventBridge: on`): S3 sends **all** events to the default event bus. Then rules with **advanced filtering** (size, metadata, key patterns, `anything-but`), **many targets** (Step Functions, ECS tasks, API destinations, 20+ services), **archive and replay**, cross-account buses.

| | S3 event notifications | EventBridge |
|---|---|---|
| Targets | SQS, SNS, Lambda | 20+ services, other accounts, APIs |
| Filtering | prefix + suffix | Full JSON pattern matching |
| Multiple consumers of the same event | Use SNS fan-out | Many rules on the same event |
| Replay / archive | ❌ | ✅ |
| Cost | Free | $1 per million events |
| Latency | Fastest | Slightly higher (still seconds) |

- **ShopFast pattern:** `images/uploads/*.jpg` → **SQS** `image-resize-queue` (buffer + retries + DLQ, dead-letter queue) → **Lambda** resize → writes `images/products/{id}/{size}.webp`. Invoice uploads → **EventBridge** rule → Step Functions (email + accounting sync).
- ⚠️ **Never write the output to the same prefix that triggers the function**: infinite loop, huge bill. Different prefix (or bucket), and a narrow filter.

### 🔴 Advanced: speed features and monitoring

- **S3 Transfer Acceleration:** uploads go to the nearest CloudFront edge, then over AWS's backbone to the bucket. Endpoint `<bucket>.s3-accelerate.amazonaws.com`. Helps for **far away users and big files** (sellers in the US uploading to Mumbai). Extra per-GB fee, charged **only if it was faster**. Use the speed comparison tool before enabling. Bucket names with dots aren't supported.
- **S3 Express One Zone:** directory buckets, single-digit ms latency and hundreds of thousands of requests per second per directory bucket, in one AZ. For ML training and interactive analytics, not for website images.
- **CRT-based clients** (AWS Common Runtime in the CLI/SDKs, Mountpoint for Amazon S3) automatically parallelize multipart and byte-range requests for high throughput.
- **Monitoring tools:**

| Tool | What it shows | Cost |
|---|---|---|
| **CloudWatch storage metrics** | `BucketSizeBytes`, `NumberOfObjects` per class, **daily** | Free |
| **CloudWatch request metrics** | `AllRequests`, `4xxErrors`, `5xxErrors`, `FirstByteLatency`, `TotalRequestLatency`, per minute, per filter (prefix/tag/access point) | 💰 per metric |
| **Server access logs** | Every request (requester, key, status, bytes, time) to a log bucket, best effort, minutes–hours delay | Storage only |
| **CloudTrail management events** | Bucket-level API calls (`PutBucketPolicy`) | Free (1 trail) |
| **CloudTrail data events** | Object-level calls (`GetObject`, `DeleteObject`) with IAM identity | 💰 $0.10 / 100k |
| **S3 Storage Lens** | Org-wide dashboard: bytes, objects, noncurrent bytes, incomplete MPU bytes, encryption, request trends | Free tier / advanced 💰 |
| **S3 Inventory** | Daily/weekly CSV/Parquet list of every object (class, encryption, replication status) | $0.0025 per million objects listed |
| **S3 Metadata** | Queryable (Iceberg) tables of object metadata, near real time | 💰 |

---

## 4. 🗺️ Architecture diagram

### 4a. Image pipeline driven by S3 events

```mermaid
flowchart LR
  S["Seller app"] -->|"presigned PUT (4.1.3)"| UP[("shopfast-images<br/>images/uploads/S-778/front.jpg")]
  UP -->|"ObjectCreated<br/>prefix images/uploads/<br/>suffix .jpg"| Q["SQS image-resize-queue<br/>(DLQ after 5 tries)"]
  Q --> L["Lambda resize<br/>(idempotent)"]
  L -->|"writes a DIFFERENT prefix"| OUT[("images/products/1042/<br/>200.webp · 800.webp")]
  UP -. "EventBridge (all events)" .-> EB["EventBridge rule<br/>size > 20 MB"]
  EB --> SF["Step Functions:<br/>flag oversized upload"]
  OUT --> CF["CloudFront (4.1.5)"]
```

### 4b. Key design: hot prefix vs spread prefixes

```
 ❌ Hot:     uploads/2026-12-20/<uuid>.jpg      → every seller writes into ONE prefix → 503 SlowDown at peak
 ✅ Spread:  uploads/S-778/2026-12-20/front.jpg  → thousands of seller prefixes → 3,500 PUT/s EACH
 ✅ Hashed:  uploads/7f/3a/<uuid>.jpg           → 256 × 256 prefixes, even spread (harder to browse)
```

---

## 5. ⚖️ When to use / when NOT to use

| Need | Use | Not |
|---|---|---|
| Process each new upload | **Event notification → SQS → Lambda** | Cron job that LISTs the bucket |
| Many consumers, complex filters, other accounts | **EventBridge** | Several overlapping notification rules (not allowed) |
| Fan-out to email + analytics + audit | **SNS** topic (or EventBridge) | One Lambda that calls everything |
| Users far from the Region uploading GBs | **Transfer Acceleration** or multipart | Acceleration for small files near the Region (pay, no gain) |
| Read 10 MB from a 50 GB file | **Byte-range GET** | Download it all |
| Ultra-low latency hot data in one AZ | **Express One Zone** | Standard + more prefixes (still ~tens of ms) |
| "Who deleted invoice-1042.pdf?" | **CloudTrail data events** on that bucket | Server access logs (no IAM context guarantees, best effort) |
| Cost and hygiene across 300 buckets | **Storage Lens** | Clicking through each bucket |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. Create SQS queue `shopfast-lab41-uploads`. **Access policy:** allow `s3.amazonaws.com` `sqs:SendMessage` with `aws:SourceArn` = your bucket ARN (template in [code/cli/events-lab.sh](code/cli/events-lab.sh)).
2. Bucket → **Properties → Event notifications → Create**: name `uploads-to-sqs`, prefix `images/uploads/`, suffix `.jpg`, event **All object create events**, destination the queue.
3. Upload `images/uploads/S-778/front.jpg`. **SQS → Send and receive messages → Poll**: see the S3 event JSON.
4. Bucket → **Properties → Amazon EventBridge → On**.
5. **S3 → Storage Lens → Default dashboard**: find total bytes, % encrypted, incomplete multipart bytes.

### 6b. AWS CLI 🟡

```bash
# Point the bucket's ObjectCreated events for images/uploads/*.jpg at an SQS queue
aws s3api put-bucket-notification-configuration --bucket <BUCKET> --notification-configuration \
  '{"QueueConfigurations":[{"Id":"uploads-to-sqs","QueueArn":"arn:aws:sqs:ap-south-1:<YOUR_ACCOUNT_ID>:shopfast-lab41-uploads","Events":["s3:ObjectCreated:*"],"Filter":{"Key":{"FilterRules":[{"Name":"prefix","Value":"images/uploads/"},{"Name":"suffix","Value":".jpg"}]}}}],"EventBridgeConfiguration":{}}'
# Expected: no output (S3 sends a test event to the queue first)

# Read the event S3 sent
aws sqs receive-message --queue-url <QUEUE_URL> --wait-time-seconds 10 \
  --query 'Messages[0].Body' --output text | python3 -c 'import json,sys; r=json.loads(sys.stdin.read())["Records"][0]; print(r["eventName"], r["s3"]["object"]["key"], r["s3"]["object"]["size"])'
# Expected: ObjectCreated:Put images/uploads/S-778/front.jpg 5000

# Turn on per-minute request metrics for one prefix (💰 ~$0.30/metric/month, delete after the lab)
aws s3api put-bucket-metrics-configuration --bucket <BUCKET> --id uploads \
  --metrics-configuration '{"Id":"uploads","Filter":{"Prefix":"images/uploads/"}}'
# Expected: no output; metrics appear in CloudWatch (AWS/S3, FilterId=uploads) after ~15 minutes

# Server access logs to a separate log bucket
aws s3api put-bucket-logging --bucket <BUCKET> --bucket-logging-status \
  '{"LoggingEnabled":{"TargetBucket":"<LOG_BUCKET>","TargetPrefix":"s3-access/<BUCKET>/"}}'
# Expected: no output

# Daily size of the bucket (free storage metric)
aws cloudwatch get-metric-statistics --namespace AWS/S3 --metric-name BucketSizeBytes \
  --dimensions Name=BucketName,Value=<BUCKET> Name=StorageType,Value=StandardStorage \
  --start-time "$(date -u -d '-3 days' +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" --period 86400 --statistics Average \
  --query 'Datapoints[].[Timestamp,Average]' --output table
# Expected: one row per day (may be empty for a bucket created today)

# Upload through Transfer Acceleration (enable it first; extra per-GB fee)
aws s3api put-bucket-accelerate-configuration --bucket <BUCKET> --accelerate-configuration Status=Enabled
aws s3 cp big-catalog.zip s3://<BUCKET>/catalog/ --endpoint-url https://s3-accelerate.amazonaws.com
# Expected: upload: ./big-catalog.zip to s3://<BUCKET>/catalog/big-catalog.zip
```

Files: [code/cli/events-lab.sh](code/cli/events-lab.sh), [code/cli/events-cleanup.sh](code/cli/events-cleanup.sh). Helper: [code/cli/prefix_spread.py](code/cli/prefix_spread.py) reads a list of keys (or `--sample`) and tells you which prefixes would be hot at your peak request rate.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) builds the image pipeline plumbing: SQS queue + DLQ (encrypted), a queue policy that only accepts events from this bucket, the bucket notification (prefix + suffix filter) with EventBridge on, an EventBridge rule for **large uploads**, a request-metrics filter, and a CloudWatch alarm on `5xxErrors`.

```hcl
resource "aws_s3_bucket_notification" "uploads" {
  bucket      = aws_s3_bucket.images.id
  eventbridge = true

  queue {
    id            = "uploads-to-sqs"
    queue_arn     = aws_sqs_queue.resize.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "images/uploads/"
    filter_suffix = ".jpg"
  }
  depends_on = [aws_sqs_queue_policy.resize]
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Queue/topic/function policies allow `s3.amazonaws.com` **only** with `aws:SourceArn` = the bucket and `aws:SourceAccount` = our account (stops the "confused deputy").
- SQS encrypted (SSE-SQS or KMS). If KMS, the key policy must let S3 use it.
- **CloudTrail data events** on `shopfast-prod-invoices` (who read/deleted what). Server access logs on everything else, into a locked-down log bucket (never log a bucket into itself).

### 📈 Scalability & HA
- SQS between S3 and Lambda absorbs spikes (2,000 uploads in a minute), retries failures, and sends poison messages to a **DLQ**.
- Key design: seller ID early in the key. Expect 503 SlowDown during sudden spikes; SDK retries + spread prefixes handle it.
- Large files: multipart with 16–64 MB parts, parallelism 8–16 (CRT client).

### 👀 Monitoring & alerts
- Alarm: `5xxErrors` (request metrics) > 0.5 % for 5 minutes; SQS `ApproximateAgeOfOldestMessage` > 120 s (resizer falling behind); DLQ `ApproximateNumberOfMessagesVisible` > 0.
- **Storage Lens** weekly review: incomplete multipart bytes, noncurrent bytes, unencrypted objects, buckets without versioning.
- **S3 Inventory** to Athena for audits ("list all objects not replicated").

### 💰 Cost
- Event notifications: free. SQS: 1M requests/month free; 2,000 uploads/min at peak ≈ cents.
- Replacing the LIST cron saved ~8M keys / 1,000 per LIST × $0.005 × 288 runs/day ≈ **$345/month**.
- Request metrics, data events and Storage Lens advanced are paid: enable where they answer a real question.
- Transfer Acceleration: only for remote, large uploads.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Lambda writes output into the trigger prefix | Infinite loop, runaway bill | Separate prefix/bucket, narrow filter, `ReservedConcurrency` guard |
| Assuming exactly-once, in-order events | Duplicate thumbnails, race conditions | Idempotent consumers (version ID / sequencer) |
| Queue policy missing `s3.amazonaws.com` | `Unable to validate destination configurations` | Add the policy **before** the notification |
| FIFO queue as destination | Not supported | Standard queue (or EventBridge → FIFO) |
| Two rules, same event, overlapping prefixes | API rejects the config | One rule → SNS fan-out, or EventBridge |
| All keys start with the date | 503 SlowDown at peak | High-cardinality part early in the key |
| Server access logs into the same bucket | Log loop, growing forever | Separate log bucket with lifecycle |
| CloudTrail data events on every bucket | Surprise bill | Only sensitive buckets / selectors |

---

## 9. 🧪 Practice lab

[Lab 3 (Real-world), part 2](../labs.md#-lab-3-real-world-ship-shopfasts-landing-page-on-a-private-bucket-behind-cloudfront) wires `images/uploads/*.jpg` → SQS with `events-lab.sh`, uploads seller photos, reads the events, and checks key spread with `prefix_spread.py`. Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **Thumbnails must be generated within seconds of upload, and bursts of 5,000 uploads must not lose work. Design?** S3 event notification (`ObjectCreated`, prefix filter) → **SQS** (with DLQ) → **Lambda**. SQS buffers and retries.
2. **An app gets HTTP 503 SlowDown when writing 10,000 objects per second. Fix?** Spread keys across more **prefixes** (3,500 writes/s per prefix) and keep SDK retries with backoff.
3. **Sellers in the US upload 2 GB videos to a Mumbai bucket and it's slow. Options?** **Multipart upload** (parallel parts) and **S3 Transfer Acceleration**.
4. **Three teams need to react to the same S3 upload with different filters. How?** Enable **EventBridge** on the bucket and create one rule per team (or S3 → SNS fan-out).
5. **Security asks who deleted an object yesterday, with the IAM identity. Which log?** **CloudTrail data events** for S3 (`DeleteObject`), if enabled on that bucket before the delete.

---

## 11. 📝 Cheat sheet

- Per prefix: **3,500 writes/s, 11,000 reads/s**. 503 SlowDown = spread keys + retry.
- Multipart > 100 MB · byte-range GETs · Transfer Acceleration for far + big · Express One Zone for ultra-low latency.
- Events → SQS / SNS / Lambda (prefix + suffix, at-least-once); EventBridge for everything else.
- Monitor: CloudWatch storage (free, daily) · request metrics (paid, 1 min) · access logs · CloudTrail data events · Storage Lens · Inventory.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**You finished the concepts.** Do the [labs](../labs.md), then check [solutions.md](../solutions.md) and the [cheat sheet](../cheatsheet.md).
