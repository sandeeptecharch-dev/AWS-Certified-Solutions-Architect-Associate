# 2.7 Security Groups, NACLs & Flow Logs: Cheat sheet

| | |
|---|---|
| **Level** | Quick revision (all levels) |
| **Prerequisites** | The three concept notes |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Recall SG vs NACL, ephemeral ports, flow log fields, limits, prices and exam cues in 5 minutes |

---

## 🧠 One line each

| Tool | Analogy | Remember |
|---|---|---|
| **Security group** | Door guard at each flat, remembers who went out | ENI level · **stateful** · **allow only** · reference other SGs |
| **Network ACL** | Building checkpost with a numbered rulebook, remembers nobody | Subnet level · **stateless** · allow **and deny** · **first match wins** |
| **VPC Flow Logs** | Visitor register / CCTV log | Who → whom, port, bytes, **ACCEPT / REJECT**. No payload |

## ⚖️ SG vs NACL in 8 rows

| | SG | NACL |
|---|---|---|
| Attached to | ENI | Subnet |
| State | Stateful | Stateless |
| Rules | Allow | Allow + deny |
| Evaluation | All rules (union) | Lowest number first, first match wins |
| Sources | CIDR, SG, prefix list | CIDR only |
| New one | In: none · Out: all | Deny all both ways |
| VPC default | In: same SG · Out: all | Allow all |
| Same-subnet traffic | Filtered | **Not** filtered |

## 🔢 Limits and numbers

| Item | Value |
|---|---|
| SG rules | 60 inbound + 60 outbound per SG (IPv4 and IPv6 counted separately) |
| SGs per ENI | 5 default, up to 16 · rules × SGs ≤ 1,000 per ENI |
| SGs per Region | 2,500 |
| SG idle timeout (tracked TCP) | 5 days default, 60 s – 5 days configurable |
| NACL rules | 20 inbound + 20 outbound (up to 40) · numbers 1–32766 · `*` = deny |
| NACLs per VPC | 200 · one NACL per subnet |
| Ephemeral ports | Linux 32768–60999 · Windows 49152–65535 · **ELB / NAT / Lambda 1024–65535** → use **1024–65535** |
| Flow log interval | 600 s (default) or 60 s · Nitro always ≤ 60 s |
| Flow log delay | ~5 min to CloudWatch Logs · ~10 min to S3 (best effort) |
| Flow log default format | 14 fields (v2) · custom formats up to v12 fields |

## 🧾 Flow log record (default v2)

```
version account-id interface-id srcaddr dstaddr srcport dstport protocol packets bytes start end action log-status
2 111122223333 eni-0a1b2c3d4e5f60718 49.36.120.15 10.0.0.25 51544 443 6 12 4210 1766046600 1766046660 ACCEPT OK
```

Protocol: 6 = TCP, 17 = UDP, 1 = ICMP. `tcp-flags`: 1 FIN, 2 SYN, 4 RST, 18 SYN-ACK.
Must-add fields: `pkt-srcaddr`, `pkt-dstaddr` (real IP behind NAT/EKS), `flow-direction`, `traffic-path`, `tcp-flags`, `az-id`.
New: `reject-reason` (v8: BPA, EC), `instance-tag`, `next-hop-*` (v11), `eks-*` pod fields (v12).

## 🔎 Troubleshooting by flow log pattern

| What you see on the destination ENI | Meaning |
|---|---|
| **No record** | Packet never arrived: route, DNS, source-side NACL/SG |
| `REJECT` ingress | Destination SG or NACL inbound |
| `ACCEPT` ingress + `REJECT` egress (reply) | **NACL** outbound ephemeral ports missing |
| `ACCEPT` both ways, still failing | Not the network: app, OS firewall, TLS |
| Timeout vs "connection refused" | Timeout = firewall drop · refused = nothing listening |

Not in flow logs: Amazon DNS (.2), IMDS (169.254.169.254), Time Sync, DHCP, license activation, packet contents.

## 💻 CLI you will reuse

```bash
aws ec2 authorize-security-group-ingress --group-id sg-db --ip-permissions \
  'IpProtocol=tcp,FromPort=5432,ToPort=5432,UserIdGroupPairs=[{GroupId=sg-app}]'           # SG referencing
aws ec2 revoke-security-group-egress --group-id sg-db --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]'
aws ec2 create-network-acl-entry --network-acl-id acl-x --ingress --rule-number 50 \
  --protocol -1 --cidr-block 203.0.113.0/24 --rule-action deny                            # emergency block
aws ec2 replace-network-acl-association --association-id aclassoc-x --network-acl-id acl-y
aws ec2 create-flow-logs --resource-type VPC --resource-ids vpc-x --traffic-type REJECT \
  --log-destination-type cloud-watch-logs --log-group-name /shopfast/prod/vpc-flow-rejects \
  --deliver-logs-permission-arn arn:aws:iam::<YOUR_ACCOUNT_ID>:role/shopfast-flowlogs-to-cwl
aws ec2 describe-flow-logs --query 'FlowLogs[].[FlowLogId,DeliverLogsStatus]'             # SUCCESS?
```

## 💰 Prices (Mumbai, December 2026, first 10 TB/month)

| Item | Price |
|---|---|
| Security groups, NACLs | Free |
| Flow logs → CloudWatch Logs Standard | $0.67/GB + $0.03/GB-month storage |
| Flow logs → CloudWatch Logs Essentials (ex-Infrequent Access) | $0.335/GB (no metric filters) |
| Flow logs → S3 or Firehose | $0.335/GB (+$0.058/GB Parquet) + S3 storage |
| Logs Insights | $0.0067/GB scanned |
| Reachability Analyzer | $0.10 per analysis |

## ✅ Best practices (ShopFast)

1. Inside the VPC, **reference SGs**, never CIDRs. Lock the **default SG**.
2. **No SSH/RDP** inbound. Use SSM Session Manager.
3. Data tier SGs: **no outbound rules**. Data NACL: in from app CIDRs only, out ephemeral to app CIDRs only.
4. NACL deny rules at **low numbers** (10–49). Associate a new NACL only **after** its rules exist.
5. Flow logs on **every VPC**: ALL → S3 Parquet (central, Object Lock), REJECT → CloudWatch with an alarm.
6. Set **log retention** before the first byte arrives. Never "Never expire".

## 🎤 Exam cues

| The question says… | Answer |
|---|---|
| "Block a specific IP address" | NACL deny (or WAF IP set) |
| "Instances in an Auto Scaling group must reach the DB" | DB SG allows the **app SG** |
| "Return traffic is blocked" / "stateless" | NACL ephemeral ports |
| "Allow only, stateful, instance level" | Security group |
| "Capture IP traffic metadata for troubleshooting / auditing" | VPC Flow Logs |
| "Inspect packet contents" | Traffic Mirroring (not Flow Logs) |
| "Find which instance sent traffic through the NAT gateway" | Flow logs `pkt-srcaddr` |
| "Cheapest long-term flow log storage, query with SQL" | S3 (Parquet) + Athena |

---

**Next topic:** [2.8 VPC endpoints & PrivateLink](../08-vpc-endpoints/notes.md): interface endpoints are ENIs with security groups, so the SG chain you built here protects them too.
