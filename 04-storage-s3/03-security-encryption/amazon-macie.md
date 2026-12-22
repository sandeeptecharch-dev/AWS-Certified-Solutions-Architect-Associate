# Amazon Macie

Amazon Macie scans your S3 buckets and tells you where sensitive data is, such as names, card numbers or passwords. It is a fully managed service, so you have no servers to run.

Related notes: [s3-security.md](s3-security.md), [s3-encryption.md](s3-encryption.md)

## Contents

- [1. What is Macie?](#1-what-is-macie)
- [2. How the alert flow works](#2-how-the-alert-flow-works)
- [3. Production example](#3-production-example)
- [4. Good to know](#4-good-to-know)
- [5. Quick revision](#5-quick-revision)

## 1. What is Macie?

Think of an airport baggage scanner. It finds the risky item and raises an alert, but someone else must act on it.

| Question | Answer |
|---|---|
| What does it scan? | Objects in S3 buckets |
| What does it look for? | Sensitive data, including **PII** (Personally Identifiable Information) |
| How does it find it? | Machine learning and pattern matching |
| What does it produce? | A **finding**, which is a report of what it found and where |

Examples of sensitive data:

| Type | Examples |
|---|---|
| Personal (PII) | Name, address, passport number |
| Financial | Credit card number, bank account number |
| Credentials | Passwords, private keys, AWS secret keys |

## 2. How the alert flow works

```text
S3 bucket --> Macie --> EventBridge --> Lambda --> Slack channel --> Security team
           analyse    notify         start      send            read and act
```

| Step | Service | What it does |
|---|---|---|
| 1 | **Macie** | Scans the bucket and creates a finding |
| 2 | **EventBridge** | Receives the finding and starts the next step |
| 3 | **Lambda** | Formats the message and sends it |
| 4 | **Slack** | Shows the alert to the security team |

## 3. Production example

1. A developer uploads a customer export with card details to a test bucket.
2. Macie scans the bucket and finds the card numbers.
3. The security team gets a Slack alert.
4. The team deletes the file or moves it to a protected bucket.

## 4. Good to know

- **Macie only reports.** It doesn't block, encrypt or delete files by itself.
- **It costs money**, based largely on how much data it inspects. Start with your most important buckets.
- **It is set up per Region.** Turn it on in each Region where you have buckets to scan.
- **Encrypted files:** to read files encrypted with your own KMS key, Macie needs permission to use that key. It can't read SSE-C files.

## 5. Quick revision

- **Macie** finds sensitive data in S3.
- **PII** is personal data that can identify someone.
- **Finding** is Macie's report of a problem.
- **Flow:** Macie, then EventBridge, then Lambda, then Slack.
- **KMS** protects the key, and **Macie** finds the sensitive data.
