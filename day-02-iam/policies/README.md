# Sample IAM policies (the city rulebook)

Every file here is a real, valid IAM policy you can read, test in the Policy Simulator, or attach. `city-library` is a made-up bucket name and `111122223333` is AWS's example account ID; swap in your own.

| File | Type | What it teaches |
|---|---|---|
| [s3-read-one-bucket.json](s3-read-one-bucket.json) | Identity-based | Least privilege: list buckets, read only one bucket. Note bucket ARN vs `bucket/*` object ARN |
| [s3-full-access-one-bucket.json](s3-full-access-one-bucket.json) | Identity-based | A broad Allow (used with the deny below) |
| [explicit-deny-delete.json](explicit-deny-delete.json) | Identity-based | **Explicit Deny beats Allow**: nobody deletes the library |
| [deny-ec2-describe-instances.json](deny-ec2-describe-instances.json) | Inline on a role | Lab 3: shut one door even though `ReadOnlyAccess` opens it |
| [require-mfa-to-stop-servers.json](require-mfa-to-stop-servers.json) | Identity-based | `Condition` with `aws:MultiFactorAuthPresent` |
| [admin-everything.json](admin-everything.json) | Identity-based | Same as `AdministratorAccess` (used for the boundary demo) |
| [permission-boundary-trainee.json](permission-boundary-trainee.json) | Permission boundary | The **maximum** a trainee can ever get: S3 and CloudWatch only |
| [trust-ec2.json](trust-ec2.json) | Role trust policy | Lets **EC2** assume a role (instance profile) |
| [trust-same-account.json](trust-same-account.json) | Role trust policy | Lets identities in **your** account assume a role (`ACCOUNT_ID` is replaced by the script) |
| [trust-cross-account-with-mfa.json](trust-cross-account-with-mfa.json) | Role trust policy | **Cross-account** access, only with MFA |
| [bucket-policy-cross-account.json](bucket-policy-cross-account.json) | Resource-based (S3 bucket policy) | A sign on the door: account B may read, **no role switch needed** |

Spot the pattern: only **trust policies** and **resource-based policies** have a `Principal`.
