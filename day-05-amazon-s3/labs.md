# 4.1 Amazon S3: Practice labs

| | |
|---|---|
| **Level** | Easy → Medium → Real-world |
| **Prerequisites** | [README.md](README.md) and the six concept notes; AWS CLI v2 signed in with `aws configure sso`; permissions for S3, SQS, CloudFront, IAM (role creation for the optional replication part); `curl`; Python 3 with `pip install boto3` |
| **Estimated cost** | Lab 1: **$0** (free tier). Lab 2: **$0**; optional CRR bonus 💰 < $0.01. Lab 3: **$0** inside the CloudFront and SQS free tiers. Optional request metrics 💰 ~$0.30/metric/month: delete them the same day. **Total: under $0.05.** |
| **Region** | `ap-south-1` (Mumbai); replica in `ap-southeast-1` (Singapore) for the bonus |

**🎓 Outcomes:** create and inspect a production-style bucket, upload with metadata and multipart, price storage classes, lock a bucket down and prove it, share files safely, undo a mass delete, serve a site from a private bucket through CloudFront, and react to uploads with events.

> ⚠️ **Cost warning.** Set an AWS Budget alert at $5 before you start. Do the labs in one sitting and run every 🧹 Cleanup, in reverse order (events → website → replication → bucket).
>
> **Untested:** every script and Terraform file was checked offline only (`shellcheck`, `terraform validate`, Python helpers on sample data). Nothing was run against a live AWS account. Read each script before you run it.

**Lab map:**

```
 Lab 1 (Easy)                        Lab 2 (Medium)                           Lab 3 (Real-world)
 s3-basics-lab.sh                    security-lab.sh                          website-lab.sh
  └► lab bucket (.lab41.env) ───────► TLS-only policy, presigned URLs   ┌───► private site bucket + OAC + CloudFront
     metadata, multipart              BPA blocks a public policy         │     deploy-site.sh (safe order)
 lifecycle-lab.sh                     s3_public_audit.py                 │    events-lab.sh
  └► classes + lifecycle.json        versioning-lab.sh                   │     images/uploads/*.jpg → SQS
     s3_cost_calc.py                  └► "rm --recursive" → undelete.py ─┘     prefix_spread.py
                                     (bonus) replication-lab.sh → Singapore
```

---

## 🟢 Lab 1 (Easy): Build ShopFast's first bucket and pay less for old files

**Goal:** create the shared lab bucket the right way, see S3's secure defaults, upload like a production app, and choose storage classes with numbers.

**Cost:** **$0** (free tier). The 40 MB multipart test file is deleted at cleanup.

### Part A: paper (5 minutes)

1. ShopFast stores a 70 GB product video. Can it use a single `PutObject`? How many parts at the CLI's default 8 MB part size? Is that allowed?
2. Which of these keys share the same prefix at depth 2: `images/products/1042/a.webp`, `images/products/1043/a.webp`, `images/uploads/S-778/a.jpg`?
3. Invoices: read often in the first 30 days, rarely after, sometimes needed **immediately** by support up to 7 years later. Pick the classes and days.

### Part B: build the bucket

```bash
cd 01-s3-fundamentals/code/cli
./s3-basics-lab.sh
```

**Expected result:**
- A bucket `shopfast-lab41-<ACCOUNT_ID>-xxxx` in `ap-south-1`, tagged, versioning **Enabled**.
- Block Public Access: all four `True`. Object ownership: `BucketOwnerEnforced`. Encryption: `AES256`.
- `head-object` shows `image/webp`, `max-age=31536000`, `seller-id` metadata.
- The second conditional write fails with `PreconditionFailed`.
- The 40 MB video has an ETag ending in `-5`.

### Part C: storage classes and lifecycle

```bash
cd ../../../02-storage-classes-lifecycle/code/cli
./lifecycle-lab.sh
python3 s3_cost_calc.py --gb 50 --objects 12000000 --reads-gb 0 --months 6     # ShopFast's thumbnails
```

**Expected result:** the invoice is `STANDARD_IA`, the thumbnail `STANDARD_IA` (a trap, see the question), the log `GLACIER_IR`; 4 lifecycle rules listed; the thumbnail calculation warns that the average object is < 128 KB.

**Questions:**
1. Why is the 4 KB thumbnail in Standard-IA a bad idea? What does it really cost per month for 12 million of them?
2. In the cost table for 2,000 GB of logs, why is `DEEP_ARCHIVE` cheapest but wrong for invoices?
3. Which lifecycle rule protects you from paying for failed uploads forever?

### 🧹 Cleanup

Keep the bucket for Labs 2 and 3. If you stop here: `cd ../../../01-s3-fundamentals/code/cli && ./cleanup.sh`.

---

## 🟡 Lab 2 (Medium): Lock the gate, then undo a disaster

**Goal:** prove the bucket only speaks HTTPS, share files without making anything public, watch Block Public Access stop a dangerous policy, then survive ShopFast's "Diwali `rm --recursive`" incident.

**Cost:** **$0**. Bonus CRR: 💰 < $0.01.

### Part A: lock the gate

```bash
cd 03-security-encryption/code/cli
./security-lab.sh
```

**Expected result:**
- `IsPublic` = `False`.
- Same presigned URL: `https` → **200**, `http` → **403**.
- 20-second URL: **200**, then **403** after 25 seconds.
- Presigned PUT from `curl` with no AWS credentials: **200**.
- The public policy is **refused** (`AccessDenied`, Block Public Access).
- `s3_public_audit.py` lists your buckets; the lab bucket shows ✅ (or only LOW findings).

### Part B: the Diwali incident

```bash
cd ../../../04-versioning-replication/code/cli
./versioning-lab.sh
```

**Expected result:**
- `price.json` has 2 versions; after the rollback it prints `"price_inr":499` again.
- After `aws s3 rm --recursive images/products/`: **0** objects listed, but the version listing shows **delete markers** with `IsLatest = True`.
- `undelete.py` dry run lists the markers and changes nothing; with `--apply` all objects come back.

### Part C (bonus, 💰 < $0.01): Cross-Region Replication

```bash
./replication-lab.sh        # Mumbai → Singapore, images/ only, Standard-IA, delete markers on
```

**Expected:** `ReplicationStatus` goes `PENDING` → `COMPLETED`; the new image appears in the `-sg` bucket. The **old** images do not (why?).

**Questions:**
1. A colleague says "the HTTP test got 403 only because the bucket is private". How does the lab prove it was the TLS-only policy?
2. The presigned URL was set to 7 days, but you signed it with SSO credentials that expire in 1 hour. When does it stop working?
3. Why didn't the old images replicate, and how would you copy them?
4. `undelete.py --since`: why would you use it after a real incident?

### 🧹 Cleanup

```bash
./replication-cleanup.sh    # only if you ran Part C
```

Keep the lab bucket for Lab 3.

---

## 🔴 Lab 3 (Real-world): Ship ShopFast's landing page on a private bucket behind CloudFront

**Goal:** the production frontend pattern (private S3 + CloudFront + OAC), a safe deploy, and the upload event pipeline sellers use.

**Cost:** **$0** inside the free tiers. CloudFront takes ~5 minutes to create and ~15 minutes to delete.

### Part A: website on CloudFront

```bash
cd 05-static-website-cloudfront/code/cli
python3 cache_headers.py site/          # what headers each file should get
./website-lab.sh
```

**Expected result:**
- CloudFront URL → **200**; direct S3 URL → **403**; `/orders/1042` deep link → **200** (SPA error mapping).
- Open the CloudFront URL in a browser: the Diwali banner with `build: v1`.

### Part B: a safe deploy

1. Copy `site/` to `/tmp/site-v2`. In `index.html` change `build: v1` → `build: v2`. Rename `assets/app.3f9c1a7e.css` to `assets/app.4d1e9b20.css` and change the `<link>` in `index.html` to match (change a colour in the CSS too).
2. Deploy and check:

```bash
./deploy-site.sh /tmp/site-v2
curl -s https://<DIST_DOMAIN>/ | grep build        # build: v2 (after the invalidation finishes, ~1 min)
curl -sI https://<DIST_DOMAIN>/assets/app.4d1e9b20.css | grep -i -E 'x-cache|cache-control'
curl -sI https://<DIST_DOMAIN>/assets/app.4d1e9b20.css | grep -i x-cache   # second time: Hit from cloudfront
```

**Expected:** v2 is live, the new CSS is cached with `max-age=31536000, immutable`, the **old** CSS file is still in the bucket (users on the old page keep working).

### Part C: upload events

```bash
cd ../../../06-performance-events-monitoring/code/cli
./events-lab.sh
```

**Expected result:** three `ObjectCreated:Put images/uploads/S-xxx/front.jpg` lines, **no** line for `logo.png`; `prefix_spread.py` shows seller prefixes with tiny shares and no 🔥.

**Questions:**
1. Why does the deploy upload `index.html` last, and invalidate only `/index.html`?
2. What would happen if the resizer Lambda wrote its output to `images/uploads/S-778/front-800.webp`?
3. Run `python3 prefix_spread.py --sample --peak-writes 8000`. Which key design is hot and how would you fix it?
4. Real world: how would you make this website survive a Mumbai Region outage?

### 🧹 Cleanup (reverse order)

```bash
cd 06-performance-events-monitoring/code/cli && ./events-cleanup.sh
cd ../../../05-static-website-cloudfront/code/cli && ./website-cleanup.sh     # ~15 minutes
cd ../../../04-versioning-replication/code/cli && ./replication-cleanup.sh   # if not done
cd ../../../01-s3-fundamentals/code/cli && ./cleanup.sh                      # all versions + the bucket
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=shopfast-lab41 --region ap-south-1 \
  --query 'ResourceTagMappingList[].ResourceARN'
# Expected: []   (CloudFront is global: check in us-east-1 too)
```

---

Answers: [solutions.md](solutions.md) · Revision: [cheatsheet.md](cheatsheet.md)
