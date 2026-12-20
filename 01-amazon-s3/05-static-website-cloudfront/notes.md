# 4.1.5 Static website on S3 + CloudFront: open a branch store near every customer

| | |
|---|---|
| **Level** | 🟢 Basic → 🟡 Intermediate → 🔴 Advanced |
| **Prerequisites** | [4.1.1](../01-s3-fundamentals/notes.md) and [4.1.3](../03-security-encryption/notes.md); [11.1 ACM](../../../11-security-compliance/01-data-security-acm-kms-secrets/01-acm/notes.md) for custom domains (optional) |
| **Estimated cost** | S3 storage for a small site: cents. CloudFront always-free tier: **1 TB data out + 10 million requests per month**. 💰 Beyond that, data out to viewers in India ≈ $0.109/GB (first 10 TB; check the CloudFront pricing page). Invalidations: first **1,000 paths/month free**, then $0.005 per path. Lab: **$0** |
| **Learning outcomes** | Host ShopFast's React frontend on a **private** S3 bucket behind CloudFront with **Origin Access Control (OAC)**, explain why the S3 website endpoint is not for production, set cache headers and invalidations for safe deploys, and add HTTPS with ACM |

> ⚠️ Code in this folder was checked offline only (`terraform validate`, `shellcheck`, `cache_headers.py selftest`). It has not been run on a live AWS account.

---

## 1. 🎯 Why this matters

> ShopFast's first website was an **S3 website endpoint** with a public bucket. Three problems in one month:
> (1) No HTTPS on the custom domain, so Chrome showed "Not secure" on the checkout link. (2) A competitor **hotlinked** 3 GB banner videos; ShopFast paid **$0.1093/GB** for their traffic. (3) A deploy uploaded new `index.html` before the new JS files, so users got a **white screen** for 10 minutes.
> Moving to **private bucket + CloudFront + OAC + ACM**, with **hashed asset names and correct cache headers**, fixed all three, and pages loaded 4x faster from the Mumbai, Chennai and Delhi edge locations.

---

## 2. 🧠 Simple analogy

**CloudFront = local branch stores of a big brand.**

| Big brand | ShopFast website |
|---|---|
| The **central warehouse** in Mumbai holds the master stock; customers never walk in | **Private S3 bucket** (the origin) |
| **Branch stores** in 600+ cities keep popular items on their shelves | **CloudFront edge locations** (cache) |
| A branch that runs out orders from the warehouse once, then serves many customers | **Cache miss** → origin fetch → **cache hit** for everyone after |
| Only the brand's **own delivery trucks** may collect from the warehouse | **OAC** (Origin Access Control): only this distribution may read the bucket |
| "Best before" stickers on each item | **Cache-Control** headers / TTL (time to live) |
| A recall notice: "remove this item from all branch shelves now" | **Invalidation** |
| The shop's signboard and security seal | **Custom domain + ACM certificate** (HTTPS) |

---

## 3. 🔍 Concept explained

### 🟢 Basic

- A **static website** = files that are the same for every user: HTML, CSS, JS, images, fonts. ShopFast's React app is built (`npm run build`) into a `dist/` folder of static files; it calls the API (`api.shopfast.com`) for dynamic data.
- **Two ways to serve it from S3:**

| | S3 **website endpoint** | S3 **REST endpoint** behind **CloudFront** |
|---|---|---|
| URL | `http://<bucket>.s3-website.ap-south-1.amazonaws.com` | `https://shopfast.com` (CloudFront) |
| HTTPS | ❌ HTTP only | ✅ ACM certificate |
| Bucket must be public | ✅ yes (BPA off) | ❌ **no**, stays private (OAC) |
| Global caching | ❌ | ✅ 600+ edge locations |
| WAF, DDoS (Shield Standard) | ❌ | ✅ |
| Redirect rules, index/error docs | ✅ built in | ✅ default root object, custom error responses, CloudFront Functions |
| Use for | Learning, quick demos | **Production** |

- **CloudFront distribution:** the CDN (Content Delivery Network) configuration. Has **origins** (where content lives), **behaviors** (path rules like `/assets/*`), a **cache policy**, and a domain like `d1234abcd.cloudfront.net`.
- **Default root object:** `index.html` is served for `https://shopfast.com/`.

### 🟡 Intermediate

- **OAC (Origin Access Control):** CloudFront signs every request to S3 with SigV4. The bucket policy allows `s3:GetObject` **only** for the service principal `cloudfront.amazonaws.com` **with** `AWS:SourceArn = <this distribution's ARN>`. Works with SSE-KMS (add the same condition to the KMS key policy). **OAI** (Origin Access Identity) is the older method: don't use it for new builds.
- **Caching rules for a single-page app (SPA):**

| Files | Name | `Cache-Control` | Why |
|---|---|---|---|
| `assets/app.3f9c1a.js`, `assets/main.8b2e.css`, images | **content hash in the name** | `public, max-age=31536000, immutable` | A new build = a new filename, so cache forever |
| `index.html` | fixed name | `no-cache` (or `max-age=60`) | Must always point to the latest hashed files |
| `robots.txt`, `manifest.json` | fixed | `max-age=300` | Small, may change |

- **Safe deploy order:** upload **new hashed assets first**, then `index.html` last, then invalidate only `/index.html`. Old users keep working (old JS is still there), new users get the new app. This fixes the white-screen bug.
- **SPA routing:** `https://shopfast.com/orders/1042` has no file in S3 → S3 returns 403/404 → CloudFront **custom error response** maps 403/404 to `/index.html` with status 200, so React Router handles the path.
- **Invalidation:** `/*` removes everything from every edge. First 1,000 paths/month free. With hashed names you only ever invalidate `/index.html`.
- **HTTPS:** ACM certificate for `shopfast.com` + `www.shopfast.com` **must be in us-east-1** for CloudFront. Viewer protocol policy: **redirect HTTP to HTTPS**. Minimum TLS policy `TLSv1.2_2021`.
- **Compression:** CloudFront compresses with gzip/Brotli when the cache policy allows it (`Managed-CachingOptimized` does).

### 🔴 Advanced

- **Security headers:** a **response headers policy** adds HSTS, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, CSP (Content-Security-Policy) at the edge.
- **CloudFront Functions** (cheap, sub-millisecond, viewer events) for URL rewrites (`/about` → `/about/index.html`), redirects, and simple header logic. **Lambda@Edge** for heavier logic (auth, image resizing at origin-request).
- **WAF** (Web Application Firewall) on the distribution: rate limiting, bot control, managed rules ([Module 11.2](../../../11-security-compliance/README.md)).
- **Signed URLs / signed cookies (CloudFront):** private content at the edge, e.g. paid course videos. Different from S3 presigned URLs: signed with a CloudFront key group, can be valid for long periods, and still cached.
- **Origin Shield:** an extra caching layer in one Region (e.g. Mumbai) to protect the origin when many edges miss at once.
- **Multiple origins:** one distribution, `/*` → S3 site, `/api/*` → ALB, `/images/*` → images bucket. One domain, no CORS problems.
- **Pricing models:** pay-as-you-go (per GB + per request, price classes to exclude expensive edges) or the newer **flat-rate plans** that bundle CloudFront, WAF and more for a fixed monthly price. Compare for your traffic.
- **Logs:** CloudFront standard logs (v2) to S3 / CloudWatch Logs / Firehose; real-time logs via Kinesis for live dashboards.

---

## 4. 🗺️ Architecture diagram

### 4a. ShopFast frontend in production

```mermaid
flowchart LR
  U["Customers in India<br/>(10M users)"] -->|"DNS: shopfast.com<br/>Route 53 alias"| CF
  subgraph Edge["CloudFront (edge: Mumbai, Chennai, Delhi, Hyderabad…)"]
    CF["Distribution<br/>ACM cert (us-east-1)<br/>WAF · HTTP→HTTPS · Brotli"]
  end
  CF -->|"/* (OAC, SigV4)"| S3[("shopfast-prod-web<br/>PRIVATE bucket<br/>BPA on · SSE")]
  CF -->|"/api/*"| ALB["ALB → ECS orders-api"]
  CF -->|"/images/*"| IMG[("shopfast-prod-images<br/>private · OAC")]
  CI["GitHub Actions<br/>(OIDC role)"] -->|"1. sync hashed assets<br/>2. upload index.html<br/>3. invalidate /index.html"| S3
```

### 4b. Why the bucket stays private

```
 Browser ──X──► https://shopfast-prod-web-<acct>.s3.ap-south-1.amazonaws.com/index.html   → 403 AccessDenied
 Browser ─────► https://shopfast.com/index.html ─► CloudFront ──(signed by OAC)──► S3      → 200 ✅

 Bucket policy:  Allow s3:GetObject
                 Principal  { Service: cloudfront.amazonaws.com }
                 Condition  AWS:SourceArn = arn:aws:cloudfront::<YOUR_ACCOUNT_ID>:distribution/E2ABCDEF123
```

---

## 5. ⚖️ When to use / when NOT to use

| Option | Use when | Not when |
|---|---|---|
| **S3 + CloudFront + OAC** | React/Vue/Angular SPA, static marketing site, docs, downloads | Server-side rendering on every request |
| **S3 website endpoint** | A 10-minute demo, redirect-only bucket | Anything with HTTPS, users or money |
| **AWS Amplify Hosting** | Small team wants Git-push deploys, previews, SSR for Next.js, without wiring CloudFront | You need full control of CloudFront, WAF, multi-origin |
| **ALB + ECS/EC2** | Server-rendered pages per user | Pure static files (costs more, scales slower) |
| **CloudFront signed URLs/cookies** | Paid or private downloads at scale | Single short-lived link → S3 presigned URL |

---

## 6. 💻 Hands-on

### 6a. Console (short) 🟢

1. **S3 → Create bucket** `shopfast-lab41-site-<YOUR_ACCOUNT_ID>` (private, defaults). Upload [code/cli/site/](code/cli/site/).
2. **CloudFront → Create distribution.** Origin: the bucket (pick the **REST** endpoint, not `s3-website`). **Origin access: Origin access control settings → Create new OAC**.
3. Viewer protocol: **Redirect HTTP to HTTPS**. Cache policy: **CachingOptimized**. Default root object: `index.html`. Price class: **Use North America, Europe, Asia, Middle East, and Africa** (or All).
4. After creation, click **Copy policy** in the banner → bucket → **Permissions → Bucket policy → Paste**.
5. **Error pages:** 403 and 404 → `/index.html`, response code 200 (SPA routing).
6. Open `https://<distribution>.cloudfront.net`. Then try the S3 URL directly: **403**. Good.

### 6b. AWS CLI 🟡

```bash
# Upload hashed assets first: cache forever
aws s3 sync dist/assets s3://<SITE_BUCKET>/assets --cache-control "public, max-age=31536000, immutable" --delete
# Expected: upload: dist/assets/app.3f9c1a.js to s3://<SITE_BUCKET>/assets/app.3f9c1a.js ...

# Upload index.html LAST: never cached by browsers
aws s3 cp dist/index.html s3://<SITE_BUCKET>/index.html --cache-control "no-cache" --content-type text/html
# Expected: upload: dist/index.html to s3://<SITE_BUCKET>/index.html

# Invalidate only index.html at the edges
aws cloudfront create-invalidation --distribution-id <DISTRIBUTION_ID> --paths /index.html \
  --query 'Invalidation.{Id:Id,Status:Status}'
# Expected: {"Id": "I2J0I21PCUYOIK", "Status": "InProgress"}

# Is the edge serving from cache? (second request should say Hit)
curl -sI https://<DISTRIBUTION_DOMAIN>/assets/app.3f9c1a.js | grep -i -E 'x-cache|cache-control|age'
# Expected: x-cache: Hit from cloudfront · cache-control: public, max-age=31536000, immutable

# Direct S3 access must fail (bucket is private)
curl -s -o /dev/null -w '%{http_code}\n' https://<SITE_BUCKET>.s3.ap-south-1.amazonaws.com/index.html
# Expected: 403
```

Files: [code/cli/site/](code/cli/site/) (a tiny ShopFast landing page with a hashed asset), [code/cli/website-lab.sh](code/cli/website-lab.sh) (bucket + OAC + distribution + policy + deploy), [code/cli/deploy-site.sh](code/cli/deploy-site.sh) (safe deploy order + invalidation), [code/cli/website-cleanup.sh](code/cli/website-cleanup.sh). Helper: [code/cli/cache_headers.py](code/cli/cache_headers.py) prints the right `Cache-Control` for each file in a build folder and flags un-hashed assets.

### 6c. Terraform 🔴

[code/terraform/](code/terraform/) creates the private site bucket, an **OAC**, a CloudFront distribution (HTTP→HTTPS, CachingOptimized managed policy, security headers policy, SPA error mapping, optional custom domain with an ACM cert from us-east-1) and the bucket policy that trusts **only** that distribution.

```hcl
resource "aws_cloudfront_origin_access_control" "site" {
  name                              = "${local.name}-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# Bucket policy: only THIS distribution may read
condition {
  test     = "StringEquals"
  variable = "AWS:SourceArn"
  values   = [aws_cloudfront_distribution.site.arn]
}
```

---

## 7. 🏭 In production (ShopFast)

### 🔐 Security
- Bucket **private**, BPA on, OAC with `AWS:SourceArn`. No public URLs to the origin.
- **HTTPS only** (redirect), TLS 1.2+, HSTS via response headers policy, **WAF** with rate limiting.
- CI deploys with a **GitHub Actions OIDC role** limited to `s3:PutObject`/`s3:DeleteObject` on the site bucket + `cloudfront:CreateInvalidation` on one distribution (Module 09).
- Never put secrets in frontend JS: everything in the bucket is public through CloudFront.

### 📈 Scalability & HA
- CloudFront absorbs traffic spikes (Big Billion Day-style sales) and serves from cache even if S3 is slow.
- **Origin failover:** an **origin group** with the Mumbai bucket as primary and the Singapore replica ([4.1.4](../04-versioning-replication/notes.md)) as secondary for 5xx/403/404.
- Cache hit ratio target **> 90 %**: hashed assets + long TTLs.

### 👀 Monitoring & alerts
- CloudWatch (us-east-1, CloudFront metrics): `5xxErrorRate`, `4xxErrorRate`, `CacheHitRate` (with additional metrics on). Alarm on 5xx > 1 % for 5 minutes.
- Standard logs to the logs bucket (lifecycle rules from [4.1.2](../02-storage-classes-lifecycle/notes.md)).
- Synthetic check (CloudWatch Synthetics canary) loading `https://shopfast.com` every 5 minutes.

### 💰 Cost
- S3 → CloudFront transfer is **free**. Users download from CloudFront, not S3, so you avoid S3's $0.1093/GB internet egress.
- 1 TB + 10M requests per month free forever. ShopFast (~40 TB/month of web traffic): pay-as-you-go vs **flat-rate plan**, run the numbers both ways.
- Hashed assets → only `/index.html` invalidations → stays inside the 1,000 free paths.
- **Price class** without the most expensive edges (South America, Australia) if few users are there.

---

## 8. ⚠️ Common mistakes & gotchas

| Mistake | What breaks | Fix |
|---|---|---|
| Using the `s3-website` endpoint as the CloudFront origin | OAC can't sign; bucket must be public | Use the **REST** endpoint (`bucket.s3.ap-south-1.amazonaws.com`) |
| ACM cert requested in `ap-south-1` | Not selectable in CloudFront | Request it in **us-east-1** |
| `index.html` cached for a day | Users see the old app after deploy | `Cache-Control: no-cache` on `index.html` |
| Uploading `index.html` before assets | White screen / 404 JS during deploy | Assets first, `index.html` last |
| `/*` invalidation on every deploy | Slow, and costs after 1,000 paths | Hashed names; invalidate `/index.html` only |
| SPA deep links return 403 | `/orders/1042` breaks on refresh | Custom error response 403/404 → `/index.html` (200) |
| SSE-KMS site bucket, KMS key policy not updated | CloudFront gets 403 from S3 | Allow `cloudfront.amazonaws.com` `kms:Decrypt` with the same SourceArn condition |

---

## 9. 🧪 Practice lab

[Lab 3 (Real-world)](../labs.md#-lab-3-real-world-ship-shopfasts-landing-page-on-a-private-bucket-behind-cloudfront) creates the private site bucket, OAC, distribution and bucket policy with `website-lab.sh`, deploys a new version with `deploy-site.sh`, proves the S3 URL is blocked, measures cache hits, and adds an S3 event notification from [4.1.6](../06-performance-events-monitoring/notes.md). Answers in [solutions.md](../solutions.md).

---

## 10. 🎤 Interview & certification questions

1. **How do you make sure users can reach S3 content only through CloudFront?** Private bucket + **OAC**; bucket policy allows `cloudfront.amazonaws.com` with `AWS:SourceArn` = the distribution ARN; Block Public Access on.
2. **You attached an ACM certificate to CloudFront but it isn't listed. Why?** CloudFront only uses certificates from **us-east-1** (N. Virginia).
3. **After each deploy, some users see the old site for hours. Fix?** `Cache-Control: no-cache` on `index.html`, hashed filenames for assets, invalidate `/index.html` on deploy.
4. **The website must stay up if the Mumbai bucket is unavailable. Design?** CRR to a Singapore bucket + CloudFront **origin group** with failover on 5xx/403/404.
5. **S3 website endpoint vs REST endpoint as origin?** Website endpoint: HTTP only to origin, needs a public bucket, supports redirect rules. REST endpoint: works with **OAC**, private bucket. Production uses REST + OAC.

---

## 11. 📝 Cheat sheet

- Production pattern: **private S3 (REST endpoint) + CloudFront + OAC + ACM (us-east-1) + WAF**.
- Bucket policy: `cloudfront.amazonaws.com` + `AWS:SourceArn` = distribution ARN.
- Hashed assets `max-age=31536000, immutable` · `index.html` `no-cache` · deploy assets → index → invalidate `/index.html`.
- SPA: 403/404 → `/index.html` (200). Free: 1 TB + 10M requests/month, 1,000 invalidation paths/month.
- Full sheet: [cheatsheet.md](../cheatsheet.md).

**Next concept:** [4.1.6 Performance, events & monitoring](../06-performance-events-monitoring/notes.md): make the warehouse fast, make it ring a bell when a box arrives, and watch it.
