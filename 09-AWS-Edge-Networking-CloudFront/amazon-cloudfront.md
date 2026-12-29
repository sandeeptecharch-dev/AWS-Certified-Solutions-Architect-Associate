# Amazon CloudFront

CloudFront is a **Content Delivery Network (CDN)**. It keeps copies of your files close to your users, so that pages, images and videos open faster.

Related notes: [aws-edge-network-and-global-accelerator.md](aws-edge-network-and-global-accelerator.md) (the network under CloudFront), [s3-performance-optimization.md](s3-performance-optimization.md) (faster S3), [amazon-route-53.md](amazon-route-53.md) (domain names)

Checked against the AWS documentation in December 2026. Where a slide is old or unclear, a box in that section says so.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. How it works](#2-how-it-works)
- [3. Security, HTTPS and your own domain](#3-security-https-and-your-own-domain)
- [4. Origins](#4-origins)
- [5. Multiple origins](#5-multiple-origins)
- [6. S3 as the origin](#6-s3-as-the-origin)
- [7. Block direct access to S3: OAC and OAI](#7-block-direct-access-to-s3-oac-and-oai)
- [8. Exercise: CloudFront with an S3 origin](#8-exercise-cloudfront-with-an-s3-origin)
- [9. Update a cached file](#9-update-a-cached-file)
- [10. Pricing](#10-pricing)
- [11. Production example](#11-production-example)
- [12. What changed since the slides](#12-what-changed-since-the-slides)
- [13. Common problems](#13-common-problems)
- [14. Quick revision](#14-quick-revision)
- [References](#references)

## 1. The idea in simple words

A factory in Mumbai makes biscuits. If every customer orders from the factory, delivery is slow. So the company keeps stock in local shops.

| In the story | In CloudFront |
|---|---|
| Factory | **Origin**: where the real file is, such as an S3 bucket |
| Regional warehouse | **Regional Edge Cache** |
| Local shop | **Edge location**, also called a Point of Presence (POP) |
| Customer | **Viewer**: the user's browser or app |
| Stock in the shop | **Cached** copy of the file |
| "Sell before" date | **TTL** (time to live): how long the copy is kept |

Your CloudFront setup is called a **distribution**. It gets an address such as `d111111abcdef8.cloudfront.net`.

## 2. How it works

```text
Viewer ─> Edge location ─> Regional Edge Cache ─> Origin
             (POP)          (bigger, keeps longer)   (S3, ALB, EC2, your data center)
```

1. A user opens `https://awswithsandeep.com/images/shoe.jpg`.
2. DNS sends the user to the edge location with the lowest delay.
3. If the edge location has the file, it answers at once. This is a **cache hit**.
4. If not, it asks the Regional Edge Cache.
5. If that also doesn't have it, CloudFront gets the file from the origin. This is a **cache miss**.
6. The file is saved in both places for the next user.

| | Edge location | Regional Edge Cache |
|---|---|---|
| How many | 750+ | 15 |
| Size | Smaller | Larger |
| Keeps | Popular files | Less popular files too, for longer |

**Some requests skip the Regional Edge Cache:**

- `PUT`, `POST`, `PATCH`, `DELETE` and `OPTIONS` requests go from the edge location to the origin.
- Dynamic requests do the same.
- If the S3 bucket is in the same Region as the Regional Edge Cache, the edge location goes directly to S3.

> **Slide numbers are old.** The slide says 100+ Points of Presence. AWS now says **750+**, in more than 50 countries. "10+ Regional Edge Caches" is still true. AWS says **15** on its features page, but its FAQ page lists 17 places.

**How long is a file cached?** The origin can say so with a `Cache-Control` header. If it doesn't, the usual default is **24 hours**.

## 3. Security, HTTPS and your own domain

| Need | Service | Remember |
|---|---|---|
| Stop network attacks (Layer 3 and 4) | **AWS Shield Standard** | Always on, and free |
| Stop web attacks (Layer 7), such as SQL injection | **AWS WAF** | You must attach it. It isn't on by itself |
| HTTPS on your domain | **AWS Certificate Manager (ACM)** | A public certificate used with CloudFront is free |
| Your own domain name | **Route 53** | Add an **alias record** to the distribution |

> **The certificate Region rule:** the certificate that users see must be in **US East (N. Virginia), `us-east-1`**, even if your bucket or server is in Mumbai. This is a very common mistake.
>
> The rule is only for viewer to CloudFront. If the origin is a load balancer, its own certificate goes in the load balancer's Region.

For **Viewer protocol policy**, choose **Redirect HTTP to HTTPS** for a normal website.

## 4. Origins

The origin is where CloudFront gets the file when it has no copy.

| Type | Examples | Can the origin be private? |
|---|---|---|
| **S3 bucket** | Images, videos, a React website | Yes, with OAC |
| **Custom origin** | EC2, ALB, API Gateway, Lambda function URL, any HTTP server, also outside AWS | No. It needs an address that CloudFront can reach over the internet |
| **VPC origin** | ALB, NLB or EC2 in a **private subnet** | Yes |

### VPC origin

Before this, an ALB behind CloudFront had to be public. A user who found its address could go around CloudFront and WAF. With a **VPC origin**, the ALB stays in a private subnet and CloudFront is the only way in from the internet.

```text
User ─> CloudFront + WAF ─> network interface (ENI) ─> private ALB ─> app servers
```

- It supports **ALB, NLB and EC2**. A Gateway Load Balancer isn't supported.
- The VPC still needs an **internet gateway**, but traffic to the origin doesn't use it. You don't change the route tables.
- An NLB must have a **security group**.
- The security group must allow CloudFront. Use the AWS managed prefix list `com.amazonaws.global.cloudfront.origin-facing`.
- It doesn't work with **gRPC**, or with Lambda@Edge origin triggers.
- Check that your Region and Availability Zone are supported.

> **Lambda function URL:** the slide lists it under public origins. You can still protect it. Set its auth type to `AWS_IAM` and use OAC, so that only your distribution can call it.

## 5. Multiple origins

One distribution can use many origins. A **cache behavior** is a rule that says "for this path, use this origin and these cache settings".

| Order | Path | Origin | Caching |
|---|---|---|---|
| 1 | `/api/*` | API Gateway | Off (`CachingDisabled`) |
| 2 | `/auth/*` | ALB | Off (`CachingDisabled`) |
| 3 | `/images/*` | S3 bucket | On (`CachingOptimized`) |
| Last | `*` (default) | S3 bucket with the website | On |

**Why is this useful?** The user sees one domain, `awswithsandeep.com`, for everything. You need one certificate and one WAF, and the browser has no cross-domain (CORS) problem.

**Rules to remember**

- CloudFront checks the paths **from top to bottom**. The **first match** wins.
- The default `*` is always checked last.
- Paths are **case-sensitive**. `*.jpg` doesn't match `LOGO.JPG`.
- CloudFront sends the **full path** to the origin. For `/images/shoe.jpg`, the S3 key must be `images/shoe.jpg`, not `shoe.jpg`.
- Never cache login or personal pages. One user could see the data of another user.
- For API Gateway and Lambda function URLs, use the origin request policy **`AllViewerExceptHostHeader`**. They expect their own name in the `Host` header.

## 6. S3 as the origin

S3 and CloudFront are the most common pair for images, videos and websites.

| Without CloudFront | With CloudFront |
|---|---|
| Every download goes to the bucket's Region | Most downloads come from a place near the user |
| You pay S3 for every request | Cached files don't create S3 requests |
| The bucket must be public, or you need presigned URLs | The bucket stays private |
| The website endpoint has no HTTPS | HTTPS works, with your own domain |

- Data from S3 to CloudFront is **free**. You pay for data from CloudFront to users.
- The slide's **1 TB free each month** is still correct, but only for **pay-as-you-go**. See [Pricing](#10-pricing).

## 7. Block direct access to S3: OAC and OAI

If the bucket is public, people can skip CloudFront and WAF, and your S3 bill grows. So keep the bucket private and let only CloudFront read it.

```text
User ─> CloudFront ─(signed request)─> private bucket    works
User ───────────────────────────────> private bucket    403 Access Denied
```

| | **OAC** (Origin Access Control) | **OAI** (Origin Access Identity) |
|---|---|---|
| Status | **Recommended** | Legacy. It still works |
| Who is allowed in the bucket policy | The CloudFront service, for **one distribution** | A special CloudFront user |
| Signing | SigV4, with short-term credentials | Older method |
| Files encrypted with SSE-KMS | Yes | No |
| Upload and delete through CloudFront (`PUT`, `DELETE`) | Yes | Not supported, or needs extra work |
| All AWS Regions | Yes | No. Not the newer ones |
| CloudFront flat-rate plans | Yes | No |

> **"OAI uses SigV2" on the slide:** the AWS pages checked for these notes don't say this. They say that OAI can **read** files even in Regions that accept only SigV4, so "OAI = SigV2" isn't a safe rule. Remember this instead: OAC uses SigV4, and OAI has the limits in the table.

### Bucket policy for OAC (use this one)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCloudFrontOAC",
      "Effect": "Allow",
      "Principal": {
        "Service": "cloudfront.amazonaws.com"
      },
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::awswithsandeep/*",
      "Condition": {
        "StringEquals": {
          "AWS:SourceArn": "arn:aws:cloudfront::111122223333:distribution/EDFDVBD6EXAMPLE"
        }
      }
    }
  ]
}
```

In simple words: "CloudFront can read the files in this bucket, but only for **my** distribution."

> **Don't remove the `Condition`.** Without it, a distribution in another person's AWS account could also read your bucket.

### Bucket policy for OAI (only to understand old setups)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCloudFrontAccess",
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::cloudfront:user/CloudFront Origin Access Identity E1EXAMPLEOAI"
      },
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::awswithsandeep/*"
    }
  ]
}
```

**Move from OAI to OAC without downtime:** put both statements in the bucket policy, change the distribution to OAC, wait until it is deployed, and then remove the OAI statement.

### If the files use SSE-KMS

The bucket policy isn't enough. The **KMS key policy** must also allow CloudFront:

```json
{
  "Sid": "AllowCloudFrontServicePrincipalSSE-KMS",
  "Effect": "Allow",
  "Principal": {
    "Service": "cloudfront.amazonaws.com"
  },
  "Action": "kms:Decrypt",
  "Resource": "*",
  "Condition": {
    "StringEquals": {
      "AWS:SourceArn": "arn:aws:cloudfront::111122223333:distribution/EDFDVBD6EXAMPLE"
    }
  }
}
```

This is for reading. For uploads through CloudFront, the AWS example also allows `kms:Encrypt` and `kms:GenerateDataKey*`. Use your own KMS key, because you can't edit the policy of the AWS managed key `aws/s3`.

### S3 website endpoint

| Bucket address | Origin type | OAC or OAI |
|---|---|---|
| `awswithsandeep.s3.ap-south-1.amazonaws.com` | S3 origin | Works |
| `awswithsandeep.s3-website.ap-south-1.amazonaws.com` | Custom origin | **Doesn't work** |

For a new website, use the first one with OAC. You don't need to turn on static website hosting in S3.

## 8. Exercise: CloudFront with an S3 origin

**Goal:** open a private image through CloudFront, and see that the S3 link is blocked.

Bucket names are unique in the whole world, so use your own name in place of `awswithsandeep`.

1. **Create the bucket.** In S3, choose **Create bucket**. Keep **Block all public access** on. Upload `image.jpg`.
2. **Try the S3 link.** Open `https://awswithsandeep.s3.ap-south-1.amazonaws.com/image.jpg`. You get **Access Denied**. This is correct.
3. **Create the distribution.** In CloudFront, choose **Create distribution**. If the console asks for a plan, read the note below. Enter a name and choose **Single website or app**.
4. **Choose the origin.** Select **Amazon S3**, then **Browse S3**, and pick your bucket.
5. **Allow private access.** Keep the recommended option for private bucket access. The slide calls it **Allow private S3 bucket access to CloudFront**. The AWS guide calls the settings **Use recommended origin settings**. This creates the OAC.
6. **Security.** Choose whether to turn on WAF. On pay-as-you-go, WAF costs extra.
7. **Create it.** CloudFront adds the OAC statement to the bucket policy for you. Check it in S3 under **Permissions**.
8. **Wait.** **Last modified** shows **Deploying**. Wait until it shows a date and time.
9. **Test.** Open `https://<your-distribution>.cloudfront.net/image.jpg`. The image opens.

**See the cache working:**

```bash
curl -I https://d111111abcdef8.cloudfront.net/image.jpg
# First time:  X-Cache: Miss from cloudfront
# Next time:   X-Cache: Hit from cloudfront
```

**Clean up:** select the distribution and choose **Disable**. Wait for the new date, choose **Delete**, and then empty and delete the bucket.

> **If you chose a flat-rate plan,** cancel the plan first. You can't delete a distribution that has one. The Free plan is cancelled at once. A paid plan ends after the billing month.

## 9. Update a cached file

You upload a new `logo.png`, but users still see the old one. CloudFront is still using its copy.

| Way | How | Use when |
|---|---|---|
| **New file name** | `app.v2.js`, `logo-2026.png` | Best for every normal release |
| **Invalidation** | Tell CloudFront to delete its copy | Urgent fix, or a file with a fixed name such as `index.html` |

```bash
aws cloudfront create-invalidation \
  --distribution-id EDFDVBD6EXAMPLE \
  --paths "/index.html" "/images/*"
```

The first **1,000 paths each month** are free for the account. `/images/*` counts as one path.

## 10. Pricing

CloudFront now has two kinds of pricing. You choose for each distribution.

| | **Pay-as-you-go** | **Flat-rate plans** |
|---|---|---|
| You pay | For data and requests used | A fixed price each month, with no extra charge |
| Free part | **1 TB** of data and **10 million** requests a month, for the whole account | The **Free plan**: **100 GB** and **1 million** requests a month |
| Price | Depends on the user's location | Free $0, Pro $15, Business $200, Premium $1,000 |
| WAF | Optional, costs extra | Included, and required |

**Limits of the Free plan:** 5 cache behaviors, 3 Free plans per account, and **no VPC origins**. VPC origins need Business, Premium or pay-as-you-go.

If you pass the limit of a plan, you don't get a bigger bill, but your site may become slower.

## 11. Production example

An online shop in Mumbai has customers in India, Europe and the US.

```text
                          ┌─ /images/* ─> S3 bucket awswithsandeep (OAC)
User ─> Route 53 ─> CloudFront + WAF
                          ├─ /api/*    ─> private ALB (VPC origin) ─> app servers
                          └─ *         ─> S3 bucket with the React website (OAC)
```

| Need | Solution |
|---|---|
| Fast product photos in London | Edge locations keep copies |
| Nobody downloads directly from S3 | Private bucket with OAC |
| Nobody attacks the app servers directly | ALB in a private subnet, with a VPC origin |
| Stop bots and SQL injection | WAF on CloudFront |
| Big sale day | Most image requests never reach S3 or the servers |
| Release a new version | New file names, and an invalidation for `/index.html` |
| HTTPS | ACM certificate in `us-east-1` |

## 12. What changed since the slides

| On the slide | Now |
|---|---|
| 100+ Points of Presence | **750+** |
| 10+ Regional Edge Caches | Still true: 15 on the AWS features page |
| 1 TB free data transfer a month | Correct for pay-as-you-go. The Free **plan** has 100 GB |
| OAI uses SigV2 | Not confirmed by the AWS docs. See [section 7](#7-block-direct-access-to-s3-oac-and-oai) |
| "Amazon Shield", "Amazon Certificate Manager" | The names are **AWS** Shield and **AWS** Certificate Manager |
| Built-in web protection with WAF | Shield Standard is built in. You must **attach** WAF |

**Fixed IP addresses:** a normal distribution has none. If a partner's firewall needs a fixed list, you can ask AWS for **Anycast static IPs**: **21** addresses for an allow list, or **3** for a main domain such as `example.com` whose DNS provider has no alias record. AWS must approve the request, you must use all edge locations, and flat-rate plans don't support it.

## 13. Common problems

| Problem | What to check |
|---|---|
| `403 Access Denied` from CloudFront | Is the OAC statement in the bucket policy? Is the distribution ID correct? |
| `403` for one file only | Does the file exist? S3 answers 403, not 404, when CloudFront can't list the bucket |
| `403` only for KMS files | Does the KMS key policy allow CloudFront? |
| `https://<distribution>/` fails, but `/index.html` works | Set **Default root object** to `index.html` |
| Users see an old file | Create an invalidation, or use a new file name |
| Certificate isn't in the list | Is it in `us-east-1`? Is it issued? |
| API Gateway returns `403` through CloudFront | Use `AllViewerExceptHostHeader`. Check that the path includes the stage |
| The wrong origin answers | Check the order of the cache behaviors |
| `502` from a custom origin | Is the origin's certificate valid, and does it match the domain name? |
| `504` | Does the origin's security group allow CloudFront? Is the server slow? |
| Can't delete the distribution | Disable it first. Cancel the pricing plan if it has one |

## 14. Quick revision

- **CloudFront** = CDN. It keeps copies near users.
- Path: viewer, **edge location**, **Regional Edge Cache**, **origin**.
- **Hit** = the copy was there. **Miss** = CloudFront went further to get it.
- Origins: **S3**, **custom** (public HTTP), **VPC origin** (private ALB, NLB, EC2).
- **Cache behaviors** send paths to different origins. The first match wins, and `*` is last.
- **OAC** = new and recommended. **OAI** = legacy.
- OAC needs a **bucket policy**. SSE-KMS also needs a **key policy**.
- OAC and OAI don't work with the S3 **website endpoint**.
- Viewer certificate = **`us-east-1`**.
- 1 TB free = **pay-as-you-go**. 100 GB = **Free plan**.

## References

- [How CloudFront delivers content](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/HowCloudFrontWorks.html) and [features, with the number of locations](https://aws.amazon.com/cloudfront/features/)
- [Origin types](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistS3AndCustomOrigins.html) and [VPC origins](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-vpc-origins.html)
- [OAC and OAI for S3](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) and [why AWS made OAC](https://aws.amazon.com/blogs/networking-and-content-delivery/amazon-cloudfront-introduces-origin-access-control-oac)
- [Cache behavior settings](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DownloadDistValuesCacheBehavior.html), [managed cache policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html) and [origin request policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-origin-request-policies.html)
- [Certificate requirements](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-requirements.html)
- [Get started with a distribution](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/GettingStarted.SimpleDistribution.html) and [delete a distribution](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/HowToDeleteDistribution.html)
- [CloudFront FAQs, with the 1 TB free tier](https://aws.amazon.com/cloudfront/faqs/), [pricing](https://aws.amazon.com/cloudfront/pricing/) and [flat-rate plans](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html)
- [Paying for invalidation](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PayingForInvalidation.html) and [Anycast static IPs](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/request-static-ips.html)
