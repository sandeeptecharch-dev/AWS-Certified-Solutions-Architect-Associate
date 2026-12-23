# S3 Performance Optimization

S3 is already fast. These five methods make it faster by doing work in parallel, or by bringing files closer to the user.

Related notes: [amazon-s3.md](amazon-s3.md) (IOPS, throughput and latency), [s3-lifecycle.md](s3-lifecycle.md), [s3-security.md](s3-security.md)

## Contents

- [1. Which method solves which problem?](#1-which-method-solves-which-problem)
- [2. Prefix partitioning](#2-prefix-partitioning)
- [3. Multipart upload](#3-multipart-upload)
- [4. Byte-range fetch](#4-byte-range-fetch)
- [5. Transfer Acceleration](#5-transfer-acceleration)
- [6. Caching with CloudFront](#6-caching-with-cloudfront)
- [7. Transfer Acceleration or CloudFront?](#7-transfer-acceleration-or-cloudfront)
- [8. Production example: a video app](#8-production-example-a-video-app)
- [9. Common problems](#9-common-problems)
- [10. Quick revision](#10-quick-revision)
- [References](#references)

## 1. Which method solves which problem?

| Problem | Use | Think of it as |
|---|---|---|
| Too many requests per second | **Prefix partitioning** | More billing counters in a supermarket |
| Slow upload of a big file | **Multipart upload** | Moving house in many boxes |
| Slow download, or you need only part of a file | **Byte-range fetch** | Opening one chapter, not the whole book |
| Users upload from far away | **Transfer Acceleration** | Taking the highway early |
| Many users download the same files | **CloudFront** | A local shop that keeps popular items |

## 2. Prefix partitioning

A **prefix** is the start of the file name (key), such as `images/a1`. When a prefix gets busy, S3 can split it into its own **partition**, like opening another billing counter.

Each partitioned prefix supports **at least**:

| Requests | Per second |
|---|---|
| Writes (PUT, COPY, POST, DELETE) | 3,500 |
| Reads (GET, HEAD) | 11,000 |

With 10 partitioned prefixes, that is at least 110,000 reads per second.

> **Older material says 5,500 reads.** AWS doubled this to 11,000 on 20 November 2026. It applies automatically to general purpose buckets.

### Choosing good names

Most apps never reach these limits, so choose names that are easy to manage. Only very busy buckets need names that spread the load.

| File names | Does it spread the load? |
|---|---|
| `logs/2024_01_05_app.log` | No. All of today's files start the same way |
| `logs/2024/01/05/app.log` | No. Easier to search and clean up, but today's files still share one prefix |
| `images/a1/img123.jpg`, `images/f7/img124.jpg` | Yes. A short hash comes early in the name |
| `iot/device-01/2024/01/06/data.json` | Yes. Each device has its own prefix, before the date |

- To S3, `/` is just another character. Adding folders alone doesn't make it faster.
- Put the part that varies (a hash, device or customer ID) **before** the date.

### 503 Slow Down

S3 adds partitions gradually. A sudden jump in traffic can return **503 Slow Down** until it finishes.

- Retry with increasing waits. The AWS SDKs do this automatically.
- Increase traffic step by step when you can.

## 3. Multipart upload

```text
Large file --> split into parts --> upload parts together --> S3 joins them
```

| Rule | Value |
|---|---|
| Recommended from | 100 MB |
| Required above | 5 GB (the limit for a single upload) |
| Part size | 5 MiB to 5 GiB (the last part can be smaller) |
| Maximum parts | 10,000 |
| Maximum file size | 50 TB |

- If one part fails, only that part is sent again.
- `aws s3 cp` does this automatically for files above **8 MB**.

```bash
# Upload a large file (multipart happens automatically)
aws s3 cp backup.zip s3://awswithsandeep/backups/

# Optional: send more parts at the same time (the default is 10)
aws configure set default.s3.max_concurrent_requests 20
```

> **Unfinished uploads cost money.** S3 keeps the parts and charges for them until the upload is completed or stopped. Add a [lifecycle rule](s3-lifecycle.md) to remove them after 7 days.

## 4. Byte-range fetch

You can download several pieces of a file at the same time, or only the piece you need.

| Use | Example |
|---|---|
| Large downloads | Fetch 8 pieces together, then join them |
| Video streaming | Jump to minute 30 without downloading the first 29 |
| Data jobs | Read only the header of a large file |
| Broken downloads | Fetch only the missing part |

```bash
# Download only the first 500 bytes
aws s3api get-object --bucket awswithsandeep \
  --key folder/my_data --range bytes=0-499 first500.output
```

> **Counting starts at 0, and both ends are included.** `bytes=0-499` is 500 bytes, and `bytes=0-500` is 501 bytes.

If a file was uploaded in parts, downloading it with the same part sizes gives the best speed. `aws s3 cp` downloads large files in parallel automatically.

## 5. Transfer Acceleration

The user sends the file to a nearby AWS **edge location**. From there, it travels to the bucket on AWS's own fast network.

```text
User in Japan --> nearby edge location ==== AWS network ====> bucket in N. Virginia
```

AWS says it can speed up long-distance transfers of larger files by **as much as 50-500%**. The real gain depends on distance, file size and internet speed, so test it with the [speed comparison tool](https://s3-accelerate-speedtest.s3-accelerate.amazonaws.com/en/accelerate-speed-comparsion.html).

```bash
# 1. Turn it on (can take up to 20 minutes to have an effect)
aws s3api put-bucket-accelerate-configuration --bucket awswithsandeep \
  --accelerate-configuration Status=Enabled

# 2. Tell the CLI to use the accelerated endpoint
aws configure set default.s3.use_accelerate_endpoint true

# 3. Upload as usual
aws s3 cp video.mp4 s3://awswithsandeep/videos/ --region us-east-1
```

Apps use this address: `awswithsandeep.s3-accelerate.amazonaws.com`

### Rules to remember

- The bucket name **must not contain dots**.
- It works for buckets in many Regions, including Mumbai, but **not all**. Check the list in the AWS docs.
- Turning it on isn't enough. The app must use the **accelerated endpoint**.
- It helps little when the user is already near the bucket.

### Cost

This is added to the normal data transfer price:

| Transfer | Extra cost per GB |
|---|---|
| Upload through an edge location in the US, Europe or Japan | $0.04 |
| Upload through any other edge location, such as India | $0.08 |
| Download to the internet | $0.04 |

If AWS finds that it wouldn't make a transfer faster, you aren't charged for acceleration. Prices are from the [S3 pricing page](https://aws.amazon.com/s3/pricing/) in December 2026.

## 6. Caching with CloudFront

**CloudFront** is a CDN (Content Delivery Network). It keeps copies of your files at edge locations close to users.

```text
First user:   user --> CloudFront --> S3     (copy is saved at the edge)
Next users:   user --> CloudFront            (fast, and S3 isn't used)
```

- It is best for files that many people download, such as images, videos, CSS and JavaScript.
- It reduces the number of requests to S3.
- Data moving from S3 to CloudFront is **free**. You pay for data going from CloudFront to users.

### Keep the bucket private

Use **Origin Access Control (OAC)**, so that people can reach files only through CloudFront. This policy goes on the bucket:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCloudFrontServicePrincipalReadOnly",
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

OAC doesn't work if the origin is an S3 **website endpoint**. Use the normal bucket address as the origin.

### Free usage

| Pricing | Free each month |
|---|---|
| Pay-as-you-go | 1 TB of data transfer and 10 million requests, for the whole account |
| Free flat-rate plan | 100 GB of data transfer and 1 million requests |

CloudFront now has both kinds of pricing, so check which one you are using on the [CloudFront pricing page](https://aws.amazon.com/cloudfront/pricing/).

## 7. Transfer Acceleration or CloudFront?

| | Transfer Acceleration | CloudFront |
|---|---|---|
| Best for | **Uploads** from far away | **Downloads** by many users |
| Keeps a copy near users | No | Yes |
| Example | Creators send videos to one bucket | Viewers watch the same video |

## 8. Production example: a video app

1. Creators far away upload with **Transfer Acceleration** and **multipart upload**.
2. Files are saved under many prefixes, such as `videos/a1/` and `videos/f7/`.
3. Viewers watch through **CloudFront**, and the bucket stays private with OAC.
4. The video player uses **byte ranges** to skip ahead.
5. A **lifecycle rule** removes unfinished uploads after 7 days.

## 9. Common problems

| Problem | What to do |
|---|---|
| `503 Slow Down` errors | Retry with increasing waits, and spread the files over more prefixes |
| Large upload fails near the end | Use multipart upload, so only the failed part is sent again |
| Transfer Acceleration makes no difference | Is the app using the accelerated endpoint? Is the user already near the bucket? |
| Can't turn on Transfer Acceleration | Does the bucket name have a dot? Is the Region supported? |
| Users see an old file through CloudFront | The old copy is still cached. Create an invalidation, or use a new file name for each version |
| CloudFront returns `403 Access Denied` | Check the OAC bucket policy and the distribution ID in it |

## 10. Quick revision

- **Prefix partitioning:** 3,500 writes and 11,000 reads per second for each partitioned prefix.
- **Multipart upload:** recommended from 100 MB, required above 5 GB.
- **Byte range:** download pieces together, or only the piece you need.
- **Transfer Acceleration:** faster **uploads** over long distances.
- **CloudFront:** faster **downloads** for many users.

## References

- [S3 performance guidelines](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html)
- [S3 performance design patterns](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance-design-patterns.html)
- [AWS announcement: 11,000 reads per second](https://aws.amazon.com/about-aws/whats-new/2026/11/amazon-s3-increases-read-request-rate/)
- [Multipart upload](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html) and its [limits](https://docs.aws.amazon.com/AmazonS3/latest/userguide/qfacts.html)
- [Transfer Acceleration](https://docs.aws.amazon.com/AmazonS3/latest/userguide/transfer-acceleration.html)
- [CloudFront with a private S3 bucket](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [CloudFront FAQs](https://aws.amazon.com/cloudfront/faqs/)
