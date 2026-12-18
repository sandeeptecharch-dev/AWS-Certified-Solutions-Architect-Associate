# Flow log queries: CloudWatch Logs Insights and Athena

**Level:** Intermediate → Advanced · **Prerequisites:** a flow log in CloudWatch Logs (Lab 3) or in S3 as Parquet (Terraform) · **Estimated cost:** Logs Insights $0.0067/GB scanned, Athena ~$5/TB scanned (Mumbai) · **Outcome:** answer "who was blocked?", "who talks the most?", "is a NACL eating replies?" in one query each.

---

## 1. Logs Insights: default format (14 fields)

For a flow log **without** `--log-format`, Logs Insights discovers the fields for you (`srcAddr`, `dstPort`, `action` …).

```sql
-- Top rejected sources and ports (last hour: choose the time range in the console)
fields @timestamp, srcAddr, dstAddr, dstPort, action
| filter action = "REJECT"
| stats count(*) as rejects by srcAddr, dstPort
| sort rejects desc
| limit 20
```

## 2. Logs Insights: ShopFast custom format (24 fields)

With a custom format, name the fields yourself with `parse` (same order as `enable-flow-logs.sh` and the Terraform `log_format`).

```sql
-- Paste this line first in every query below
parse @message "* * * * * * * * * * * * * * * * * * * * * * * *" as ver, acct, eni, src, dst, sport, dport, proto, pkts, bytes, fstart, fend, action, status, vpc, subnet, instance, flags, pktsrc, pktdst, az, dir, path, awssvc
```

```sql
-- (a) Who knocked on the database port and was refused?
| filter action = "REJECT" and dport = "5432"
| stats count(*) as attempts by pktsrc, eni
| sort attempts desc
```

```sql
-- (b) Top talkers by bytes (real source behind NAT = pktsrc)
| filter action = "ACCEPT"
| stats sum(bytes) as total_bytes by pktsrc, pktdst, dport
| sort total_bytes desc
| limit 10
```

```sql
-- (c) Egress REJECTs. If sport is a service port (80, 443, 5432) the packet was a REPLY. SGs never block replies,
--     so a NACL dropped it. If sport is a high port, an outbound SG (or NACL) rule blocked a NEW connection.
| filter dir = "egress" and action = "REJECT"
| stats count(*) as dropped by eni, src, sport, dst
| sort dropped desc
```

```sql
-- (d) S3 traffic that is NOT using the gateway endpoint (traffic-path 7) = NAT cost leak
| filter awssvc = "S3" and dir = "egress" and path != "7"
| stats sum(bytes) as bytes_via_nat by pktsrc
| sort bytes_via_nat desc
```

```sql
-- (e) New inbound TCP connections only (SYN = 2) per minute, to spot scans
| filter dir = "ingress" and flags = "2"
| stats count(*) as new_conns by bin(1m)
```

## 3. Athena on S3 Parquet (Terraform output `s3_location`)

Partition projection: Athena works out the partitions from the path, so you never run `MSCK REPAIR TABLE`.

```sql
CREATE EXTERNAL TABLE IF NOT EXISTS shopfast_vpc_flow_logs (
  version int, account_id string, interface_id string, srcaddr string, dstaddr string,
  srcport int, dstport int, protocol bigint, packets bigint, bytes bigint,
  start bigint, `end` bigint, action string, log_status string,
  vpc_id string, subnet_id string, instance_id string, tcp_flags int,
  pkt_srcaddr string, pkt_dstaddr string, az_id string, flow_direction string,
  traffic_path int, pkt_dst_aws_service string
)
PARTITIONED BY (`aws-account-id` string, `aws-service` string, `aws-region` string,
                `year` string, `month` string, `day` string, `hour` string)
STORED AS PARQUET
LOCATION 's3://shopfast-prod-flowlogs-<YOUR_ACCOUNT_ID>-ap-south-1/prod/AWSLogs/'
TBLPROPERTIES (
  'projection.enabled'             = 'true',
  'projection.aws-account-id.type' = 'enum',   'projection.aws-account-id.values' = '<YOUR_ACCOUNT_ID>',
  'projection.aws-service.type'    = 'enum',   'projection.aws-service.values'    = 'vpcflowlogs',
  'projection.aws-region.type'     = 'enum',   'projection.aws-region.values'     = 'ap-south-1',
  'projection.year.type'  = 'integer', 'projection.year.range'  = '2026,2035',
  'projection.month.type' = 'integer', 'projection.month.range' = '1,12', 'projection.month.digits' = '2',
  'projection.day.type'   = 'integer', 'projection.day.range'   = '1,31', 'projection.day.digits'   = '2',
  'projection.hour.type'  = 'integer', 'projection.hour.range'  = '0,23', 'projection.hour.digits'  = '2',
  'storage.location.template' = 's3://shopfast-prod-flowlogs-<YOUR_ACCOUNT_ID>-ap-south-1/prod/AWSLogs/aws-account-id=${aws-account-id}/aws-service=${aws-service}/aws-region=${aws-region}/year=${year}/month=${month}/day=${day}/hour=${hour}'
);
```

Parquet column names use **underscores** (`pkt_srcaddr`), the text format uses dashes (`pkt-srcaddr`). Always filter on the partitions (`year`, `month`, `day`, `hour`): that is what keeps the scan, and the bill, small.

```sql
-- The 2 AM incident: biggest egress flows in one hour, with the real source behind the NAT
SELECT pkt_srcaddr, dstaddr, dstport, sum(bytes)/1024/1024/1024 AS gb
FROM shopfast_vpc_flow_logs
WHERE year='2026' AND month='12' AND day='14' AND hour='02'
  AND flow_direction='egress' AND action='ACCEPT'
GROUP BY pkt_srcaddr, dstaddr, dstport
ORDER BY gb DESC
LIMIT 10;
-- Expected: 10.0.17.42 | 185.220.101.7 | 4444 | 38.9
```

```sql
-- Egress GB per ENI and AZ inside the VPC (starting point for cross-AZ cost: $0.01/GB each way).
-- Add the v11 field next-hop-az-id to your format to see the destination AZ directly.
SELECT interface_id, az_id, sum(bytes)/1024/1024/1024 AS gb
FROM shopfast_vpc_flow_logs
WHERE year='2026' AND month='12' AND day='14' AND flow_direction='egress' AND traffic_path=1
GROUP BY interface_id, az_id
ORDER BY gb DESC
LIMIT 20;
```
