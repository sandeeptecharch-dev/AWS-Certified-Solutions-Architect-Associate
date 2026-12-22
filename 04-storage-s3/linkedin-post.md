# LinkedIn post: 4.1 Amazon S3

**Level:** Beginner · **Prerequisites:** none · **Estimated cost:** free · **Outcome:** a ready-to-paste post for the Amazon S3 lesson.

Image to attach: `linkedin-image.svg` (open in a browser, export as 1200×1200 PNG; a PNG export, `linkedin-image.png`, is included).

---

```text
11:40 PM, sale night. A cleanup script ran "aws s3 rm --recursive" on PROD instead of dev.
41,000 product images gone. Versioning was off. 😬

The fix took 4 minutes the next time it happened. Here's what changed.

🧠 Think of Amazon S3 as an unlimited warehouse with labelled boxes.
Bucket = the warehouse. Object = a box. Key = the label on the box.

🔍 6 things every S3 bucket in production needs:

↩️ Versioning
A delete only adds a "delete marker". Remove the marker and the file is back.

🧊 The right shelf (storage class)
Logs: Standard → IA at 30 days → Glacier IR at 90 → Deep Archive at 180 → delete at 7 years.
Our log bill dropped ~85%.

🔒 Block Public Access + a TLS-only bucket policy
Need to share a file? Use a presigned URL that expires. Never a public bucket.

🔑 SSE-KMS + Bucket Key for sensitive data
Every invoice read is logged, and KMS calls drop by up to 99%.

🏬 CloudFront + OAC in front
The bucket stays private. Users get HTTPS, edge caching and lower data-out cost.

🔔 Events, not polling
New upload → SQS → Lambda resizes the image in ~2 seconds.

🏭 How ShopFast (10M users) runs it:
Product images in Intelligent-Tiering, replicated Mumbai → Singapore.
Invoices encrypted with a customer managed key, backups in an Object Lock vault nobody can empty.
Keys start with the seller ID, so 9 PM sale uploads don't hit "503 SlowDown".

⚠️ Mistake to avoid:
Moving tiny files (< 128 KB) to Standard-IA "to save money".
Each one is billed as 128 KB. The bill goes UP.

💬 Which S3 setting saved you (or would have)? Versioning, lifecycle or Block Public Access? 👇

#AWS #AmazonS3 #DevOps #CloudComputing #SolutionsArchitect #CloudSecurity #FinOps #LearningInPublic
```

---

**Character count:** 1683 / 2000 (including spaces, emojis and hashtags; counted as Unicode characters).
