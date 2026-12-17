# 2.9 VPC Connectivity Options: Cheat sheet

| | |
|---|---|
| **Level** | Quick revision (all levels) |
| **Prerequisites** | The five concept notes |
| **Estimated cost** | Free (reading) |
| **Learning outcomes** | Recall the five options, their limits, prices and exam cues in 5 minutes |

---

## 🧠 One line each

| Option | Analogy | Remember |
|---|---|---|
| **VPC peering** | Footbridge between 2 societies | 1-to-1, **not transitive**, **no overlap**, no edge-to-edge, free hourly |
| **Transit Gateway** | Central bus terminal | Hub for 1000s of VPCs + VPN + DX; route tables = segmentation |
| **Site-to-Site VPN** | Armoured van on the highway | IPsec over internet, **2 tunnels**, BGP, minutes to set up |
| **Client VPN** | Personal security pass | People's laptops, OpenVPN/TLS, SAML SSO, split tunnel |
| **Direct Connect** | Private expressway | Dedicated fibre, weeks to set up, **not encrypted by default**, needs 2 locations for HA |

## 🔢 Limits and numbers

| Item | Value |
|---|---|
| Peerings per VPC | 50 default (up to 125) · 1 per VPC pair · pending request expires in 7 days |
| Full mesh | n × (n − 1) / 2 (20 VPCs = 190) |
| Peering MTU | 9001 same Region · 1500 inter-Region (and no SG referencing across Regions) |
| TGW | 5 per account · 5,000 attachments · 20 route tables · 10,000 routes · 50 peering attachments |
| TGW bandwidth | 100 Gbps per VPC attachment per AZ · MTU 8500 (VPN 1500) |
| VPN tunnel | 1.25 Gbps standard · **5 Gbps large tunnels (TGW / Cloud WAN only)** · 2 tunnels per connection |
| VPN Concentrator | 25+ sites, 5 Gbps total, 100 Mbps per site, TGW only |
| Client VPN client CIDR | /12 to /22, no overlap · session timeout 8–24 h |
| DX dedicated | 1, 10, 100 Gbps (400 Gbps at some locations) · MACsec on 10G+ |
| DX hosted | 50 Mbps to 25 Gbps via partner · 1 VIF per hosted connection |
| DX resilience | Max: 2 conns × 2 locations (99.99%) · High: 1 × 2 locations (99.9%) · Dev/test: 2 × 1 location |

## 💰 Prices (ap-south-1, December 2026, from the AWS price list)

| Item | Price |
|---|---|
| VPC peering | $0 hourly · same AZ ID free · cross-AZ $0.01/GB each way |
| TGW attachment (VPC, VPN, DX, peering) | **$0.07/hour** (~$51/month) |
| TGW data processing | **$0.02/GB** |
| Site-to-Site VPN | **$0.05/hour** per connection · large tunnels $0.60/hour · Concentrator $1.95/hour + $0.01/hour per site |
| Client VPN | **$0.15/hour** per association + **$0.05/hour** per connected user |
| DX dedicated port | 1G **$0.30/hour** · 10G $2.25/hour · 100G $22.50/hour |
| DX hosted port | 50M $0.03 · 500M $0.20 · 1G $0.33 · 10G $2.48 per hour |
| DX data out | ~$0.045/GB at Mumbai DX locations (higher at far locations); data in free |
| Internet data out (for VPN) | $0.1093/GB first 10 TB, then $0.085 |
| Reachability Analyzer | $0.10 per analysis |

## ⌨️ CLI you will actually use

```bash
# Peering
aws ec2 create-vpc-peering-connection --vpc-id <A> --peer-vpc-id <B>
aws ec2 accept-vpc-peering-connection --vpc-peering-connection-id <pcx>
aws ec2 create-route --route-table-id <rt> --destination-cidr-block <peer-cidr> --vpc-peering-connection-id <pcx>

# Transit Gateway
aws ec2 create-transit-gateway --options DefaultRouteTableAssociation=disable,DefaultRouteTablePropagation=disable
aws ec2 create-transit-gateway-vpc-attachment --transit-gateway-id <tgw> --vpc-id <vpc> --subnet-ids <tgw-subnets>
aws ec2 associate-transit-gateway-route-table / enable-transit-gateway-route-table-propagation
aws ec2 search-transit-gateway-routes --transit-gateway-route-table-id <rt> --filters Name=state,Values=active,blackhole

# Site-to-Site VPN
aws ec2 create-customer-gateway --type ipsec.1 --bgp-asn 65020 --ip-address <public-ip>
aws ec2 create-vpn-connection --type ipsec.1 --customer-gateway-id <cgw> --transit-gateway-id <tgw> --options '{"StaticRoutesOnly":false}'
aws ec2 describe-vpn-connections --query 'VpnConnections[].VgwTelemetry[].[OutsideIpAddress,Status]'

# Client VPN
aws ec2 create-client-vpn-endpoint --client-cidr-block 172.21.0.0/22 --split-tunnel ...
aws ec2 associate-client-vpn-target-network / authorize-client-vpn-ingress --access-group-id <group>

# Direct Connect
aws directconnect describe-locations
aws directconnect create-direct-connect-gateway --direct-connect-gateway-name shopfast-dxgw --amazon-side-asn 64513
aws directconnect describe-virtual-interfaces --query 'virtualInterfaces[].[virtualInterfaceName,virtualInterfaceState]'

# Prove a path (💰 $0.10)
aws ec2 create-network-insights-path --source <eni> --destination <eni> --protocol tcp --destination-port 443
aws ec2 start-network-insights-analysis --network-insights-path-id <path>
```

## 🎯 Exam cues

| The question says… | Answer |
|---|---|
| "A peers B, B peers C, A must reach C" | Peer A↔C, or Transit Gateway |
| "Hundreds of VPCs, many accounts, central routing" | Transit Gateway + RAM |
| "Isolate dev from prod on a shared hub" | TGW route tables (association/propagation), blackhole |
| "Connect on-prem quickly, encrypted, over internet" | Site-to-Site VPN |
| "More than 1.25 Gbps over VPN" | TGW + ECMP (BGP), or 5 Gbps large tunnels |
| "Consistent, high bandwidth, low latency to on-prem" | Direct Connect |
| "DX must be highly available" | 2 DX locations (+ VPN backup) |
| "DX traffic must be encrypted" | MACsec or IPsec VPN over DX |
| "One DX, VPCs in several Regions" | Transit/private VIF → DX gateway |
| "Remote employees, SSO, access private subnets" | Client VPN (SAML) |
| "Overlapping CIDRs, expose one service" | PrivateLink (2.8) |
| "Branch offices talk to each other via AWS" | VPN CloudHub (VGW) / TGW |

## ✅ Best practices (ShopFast)

1. Unique, planned CIDRs everywhere (2.1). Overlap breaks every option here.
2. TGW in a network account, defaults **off**, one route table per segment, blackholes for forbidden ranges.
3. Peering only for a few heavy, simple pairs.
4. VPN: **BGP**, both tunnels configured, two customer devices, `TunnelState` alarm per tunnel, PSKs in Secrets Manager.
5. Client VPN: SAML + MFA, group rules, split tunnel, logs for 1 year. Session Manager for shell-only users.
6. DX: two locations, VPN backup, MACsec or VPN-over-DX for sensitive data, quarterly failover test.
7. Tag everything, budget alerts, delete lab TGW attachments and VPNs the same day.

---

**Back to:** [README.md](README.md) · [labs.md](labs.md) · [solutions.md](solutions.md)
