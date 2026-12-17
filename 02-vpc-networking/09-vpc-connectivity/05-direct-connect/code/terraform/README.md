# Terraform: Direct Connect gateway + transit VIFs (reference)

**Level:** Advanced · **Cost:** 💰 the DX ports themselves (1 Gbps dedicated $0.30/hour in Mumbai) + data out per GB + $0.07/hour TGW DX attachment.

> ⚠️ **Reference code.** Checked offline with `terraform validate` (Terraform 1.17, AWS provider 6.x). **Never applied**: Direct Connect needs a physical connection (`dxcon-…`) ordered from AWS or a DX Partner, plus a cross-connect at the DX location.

| File | Purpose |
|---|---|
| `versions.tf` | Versions, S3 remote state, default tags |
| `variables.tf` | TGW ID, DXGW ASN 64513, on-prem ASN 65020, allowed prefixes, connections + VLANs, BGP keys (sensitive) |
| `main.tf` | DX gateway, association with the TGW (allowed prefixes), one transit VIF per connection (MTU 8500), `ConnectionState` and 50%-utilisation alarms |
| `outputs.tf` | DXGW ID, VIF IDs, BGP peering details for the network team |

The connections themselves (`aws_dx_connection`) are deliberately **not** in this code: ordering a port is a purchasing decision, done once with the Resiliency Toolkit in the console.
