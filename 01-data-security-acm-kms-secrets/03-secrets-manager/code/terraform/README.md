# Terraform: ShopFast orders DB secret (Secrets Manager)

**Level:** Intermediate → Advanced · **Cost:** 💰 $0.40/secret/month (+ replica) + $0.05 per 10,000 calls; dedicated KMS key $1/month (free while pending deletion). A lab hour costs < $0.01.

> Checked offline with `terraform validate` (Terraform 1.17.3, AWS provider 6.75.0). Not applied to a live account. Needs **Terraform ≥ 1.11** (ephemeral resources + write-only arguments).

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state (`use_lockfile`), default tags |
| `variables.tf` | Environment, service, optional existing KMS key, DB user/host, `secret_version`, reader role name, recovery window, optional replica Region |
| `main.tf` | Optional dedicated CMK (decrypt only via Secrets Manager), secret + **write-only** generated password, ECS task execution role with read access to **this one secret**, deny-by-default resource policy |
| `outputs.tf` | Secret ARN, reader role ARN, and a ready-to-paste ECS `secrets` block |

```bash
cp backend.hcl.example backend.hcl && cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan                  # note: no password appears anywhere in the plan
terraform apply
terraform output ecs_secrets_snippet
grep -c password terraform.tfstate || true   # only the key names, never the value (state is remote; pull it to check)
terraform destroy               # 🧹 secret recoverable for recovery_window_in_days, key pending deletion 7 days
```

Design rules baked in:

- **Password never in state**: `ephemeral "aws_secretsmanager_random_password"` + `secret_string_wo`. Bump `secret_version` to write a new one (or let rotation do it).
- **One role, one secret, one action**: `GetSecretValue` on this ARN, and `kms:Decrypt` only `kms:ViaService = secretsmanager`.
- **Resource policy deny** for every other principal (except a named break-glass role). Add the rotation Lambda's role when you enable rotation.
- For the **Aurora master user**, prefer `manage_master_user_password = true` on `aws_rds_cluster` instead of this module: RDS then owns and rotates the secret.
