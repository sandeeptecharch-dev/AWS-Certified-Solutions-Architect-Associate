# Lab 1: Secure your new AWS account

> **City analogy:** You just got the keys to your house. Before you invite anyone in, put the **master key in a safe** (MFA) and set up a **low-balance alert** on your electricity meter (a budget).

**Time:** 20 minutes · **Cost:** free

## Step 1: Create (or sign in to) your AWS account
1. Go to <https://aws.amazon.com/> and choose **Create an AWS Account** (skip if you already have one).
2. New accounts start on the **Free plan** (up to 6 months, with sign-up credits). Read the current terms on the [Free Tier page](https://aws.amazon.com/free/).
3. Sign in as the **root user** (the email you signed up with).
4. Note your **12-digit Account ID**: click your name (top right). Write it here: `____________`

## Step 2: Turn on MFA for the root user
1. Top right, click your account name → **Security credentials**.
2. Under **Multi-factor authentication (MFA)** → **Assign MFA device**.
3. Choose **Passkey or security key** or **Authenticator app** (Google Authenticator, Microsoft Authenticator, Authy...).
4. Scan the QR code and enter two codes (authenticator app) or follow the passkey prompt.
5. Sign out and sign back in to confirm MFA is asked.

**Check:** On the same page, under **Access keys**, there should be **none** for root. If there are, delete them.

> Why: the root user can do anything, including closing the account. MFA means a stolen password alone is not enough.

## Step 3: Create a zero-spend budget
1. Search for **Billing and Cost Management** → **Budgets** → **Create budget**.
2. Choose **Use a template (simplified)** → **Zero spend budget**.
3. Enter your email address → **Create budget**.
4. (Optional) Create a second **Monthly cost budget** of $5 for a little buffer.

> Analogy: a prepaid phone that SMSes you the moment you spend your first rupee.

## Step 4: Explore the Region selector
1. Top right, open the **Region** menu. Count the Regions listed.
2. Switch to the Region closest to you (e.g. **Asia Pacific (Mumbai) ap-south-1**).
3. Open **IAM**. Notice the Region menu now says **Global**. IAM is a global service.
4. Open **EC2**. The Region menu is back. EC2 is a regional service.

## Step 5: Open CloudShell
1. Click the **CloudShell** icon (`>_`) in the top bar.
2. When the terminal loads, run:

```bash
aws --version
aws sts get-caller-identity
```

`get-caller-identity` prints your Account ID and who you are signed in as. If it shows `arn:aws:iam::<id>:root`, you are the root user. (Creating a safer admin identity is part of the IAM section.)

## Reflect
- Which Region did you choose and which LDDPS factor decided it? (Latency, Data residency, Disaster recovery, Pricing, Service availability)
- Which services showed **Global** in the Region menu?

Next: [Lab 2: Explore the global infrastructure with the CLI](lab-02-explore-global-infra.md)
