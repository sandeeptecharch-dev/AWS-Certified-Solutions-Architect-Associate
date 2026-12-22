#!/usr/bin/env bash
# Labs 2 and 3 (11.4): build an egress firewall for a tiny ShopFast VPC, then try to break out of it.
#
#   ./nfw-lab.sh policy   Lab 2: rule groups + firewall policy only. No firewall, so no hourly charge.
#   ./nfw-lab.sh live     Lab 3: 💰 VPC + ONE firewall endpoint + one t3.micro
#   ./nfw-lab.sh test     Lab 3: run the breakout tests from the instance (SSM Run Command, no SSH)
#   ./nfw-lab.sh logs     Lab 3: save the ALERT log to alerts.json and summarise it
#
# 💰 COST of "live" in Mumbai: firewall endpoint $0.395/hour + $0.065/GB, t3.micro ~$0.0112/hour
#    (free tier eligible), public IPv4 $0.005/hour. About $0.41 per hour, ~$300 if you forget it for a month.
#    Run ./cleanup.sh the moment you finish.
# Everything is tagged Project=shopfast-lab114. IDs are saved in .lab114.env.
# Prereqs: AWS CLI v2 signed in (aws configure sso), Python 3; permission for Network Firewall, EC2, IAM, SSM, Logs.
set -euo pipefail

export AWS_REGION="${AWS_REGION:-ap-south-1}"
export AWS_PAGER=""
TAG="shopfast-lab114"
CLI_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_FILE="$CLI_DIR/.lab114.env"
LOG_GROUP="/aws/vendedlogs/network-firewall/${TAG}-alert"
VPC_CIDR="10.0.0.0/16"; FW_CIDR="10.0.0.0/28"; APP_CIDR="10.0.16.0/24"

tags() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=$TAG},{Key=Environment,Value=lab}]"; }
save() { echo "$1=$2" >> "$STATE_FILE"; }
load() {
  [ -f "$STATE_FILE" ] || { echo "No $STATE_FILE. Run the earlier step first."; exit 1; }
  # shellcheck disable=SC1090
  source "$STATE_FILE"
}

make_policy() {
  if [ -f "$STATE_FILE" ]; then echo "$STATE_FILE already exists: run ./cleanup.sh first."; exit 1; fi
  : > "$STATE_FILE"
  save AWS_REGION "$AWS_REGION"

  echo "1/3 Build the rule group JSON files from lab-deny.rules and lab-domains.txt"
  python3 - "$CLI_DIR" "$VPC_CIDR" <<'PY'
import json, pathlib, sys
here, home = pathlib.Path(sys.argv[1]), sys.argv[2]
base = {"RuleVariables": {"IPSets": {"HOME_NET": {"Definition": [home]}}},
        "StatefulRuleOptions": {"RuleOrder": "STRICT_ORDER"}}
deny = dict(base, RulesSource={"RulesString": (here / "lab-deny.rules").read_text()})
names = [x.strip() for x in (here / "lab-domains.txt").read_text().splitlines()]
names = [x for x in names if x and not x.startswith("#")]
allow = dict(base, RulesSource={"RulesSourceList": {
    "Targets": names, "TargetTypes": ["TLS_SNI"], "GeneratedRulesType": "ALLOWLIST"}})
(here / ".deny.json").write_text(json.dumps(deny, indent=2))
(here / ".allow.json").write_text(json.dumps(allow, indent=2))
PY

  echo "2/3 Dry run (AWS checks the rules, creates nothing), then create both rule groups"
  local kind arn
  for kind in deny allow; do
    aws network-firewall create-rule-group --rule-group-name "${TAG}-${kind}" --type STATEFUL --capacity 100 \
      --rule-group "file://$CLI_DIR/.${kind}.json" --dry-run >/dev/null
    arn=$(aws network-firewall create-rule-group --rule-group-name "${TAG}-${kind}" --type STATEFUL --capacity 100 \
      --rule-group "file://$CLI_DIR/.${kind}.json" --tags "Key=Project,Value=$TAG" \
      --query RuleGroupResponse.RuleGroupArn --output text)
    save "RG_${kind^^}" "$arn"
  done
  load

  echo "3/3 Firewall policy: strict order, default = drop + alert"
  cat > "$CLI_DIR/.policy.json" <<JSON
{
  "StatelessDefaultActions": ["aws:forward_to_sfe"],
  "StatelessFragmentDefaultActions": ["aws:forward_to_sfe"],
  "StatefulEngineOptions": {"RuleOrder": "STRICT_ORDER", "StreamExceptionPolicy": "REJECT"},
  "StatefulDefaultActions": ["aws:drop_established_app_layer_to_server", "aws:alert_established_app_layer_to_server"],
  "StatefulRuleGroupReferences": [
    {"ResourceArn": "$RG_DENY", "Priority": 100},
    {"ResourceArn": "$RG_ALLOW", "Priority": 300}
  ]
}
JSON
  local policy
  policy=$(aws network-firewall create-firewall-policy --firewall-policy-name "${TAG}-policy" \
    --firewall-policy "file://$CLI_DIR/.policy.json" --tags "Key=Project,Value=$TAG" \
    --query FirewallPolicyResponse.FirewallPolicyArn --output text)
  save POLICY "$policy"
  echo "✅ Policy ready: $policy"
  echo "   No firewall uses it yet, so there is no endpoint-hour charge."
}

go_live() {
  load
  [ -n "${POLICY:-}" ] || { echo "Run ./nfw-lab.sh policy first."; exit 1; }
  [ -z "${VPC:-}" ] || { echo "The live lab already exists. Run ./nfw-lab.sh test, or ./cleanup.sh."; exit 1; }
  echo "💰 This starts ONE Network Firewall endpoint: about \$0.41 per hour in total until you run ./cleanup.sh."
  read -r -p "Type yes to continue: " OK
  [ "$OK" = "yes" ] || { echo "Nothing created."; exit 0; }

  local az vpc igw fw_sub app_sub rt_fw rt_app rt_edge sg role state eni_ep inst assoc
  az=$(aws ec2 describe-availability-zones --query 'AvailabilityZones[0].ZoneName' --output text)

  echo "1/7 VPC, internet gateway, firewall subnet ($FW_CIDR), app subnet ($APP_CIDR) in $az"
  vpc=$(aws ec2 create-vpc --cidr-block "$VPC_CIDR" --tag-specifications "$(tags vpc ${TAG}-vpc)" \
    --query Vpc.VpcId --output text)
  save VPC "$vpc"
  aws ec2 wait vpc-available --vpc-ids "$vpc"
  aws ec2 modify-vpc-attribute --vpc-id "$vpc" --enable-dns-hostnames
  igw=$(aws ec2 create-internet-gateway --tag-specifications "$(tags internet-gateway ${TAG}-igw)" \
    --query InternetGateway.InternetGatewayId --output text)
  save IGW "$igw"
  aws ec2 attach-internet-gateway --internet-gateway-id "$igw" --vpc-id "$vpc"
  fw_sub=$(aws ec2 create-subnet --vpc-id "$vpc" --cidr-block "$FW_CIDR" --availability-zone "$az" \
    --tag-specifications "$(tags subnet ${TAG}-firewall-a)" --query Subnet.SubnetId --output text)
  save SUBNET_FW "$fw_sub"
  app_sub=$(aws ec2 create-subnet --vpc-id "$vpc" --cidr-block "$APP_CIDR" --availability-zone "$az" \
    --tag-specifications "$(tags subnet ${TAG}-app-a)" --query Subnet.SubnetId --output text)
  save SUBNET_APP "$app_sub"

  echo "2/7 Firewall with one endpoint (💰 the meter starts here)"
  aws network-firewall create-firewall --firewall-name "${TAG}-fw" --firewall-policy-arn "$POLICY" \
    --vpc-id "$vpc" --subnet-mappings "SubnetId=$fw_sub" --tags "Key=Project,Value=$TAG" >/dev/null
  save FIREWALL "${TAG}-fw"

  echo "3/7 Waiting for the endpoint (usually several minutes)"
  state=""
  for _ in $(seq 1 80); do
    state=$(aws network-firewall describe-firewall --firewall-name "${TAG}-fw" \
      --query FirewallStatus.Status --output text)
    [ "$state" = "READY" ] && break
    sleep 15
  done
  [ "$state" = "READY" ] || { echo "Not READY after 20 minutes. Check the console, then run ./cleanup.sh."; exit 1; }
  eni_ep=$(aws network-firewall describe-firewall --firewall-name "${TAG}-fw" \
    --query "FirewallStatus.SyncStates.\"$az\".Attachment.EndpointId" --output text)
  save ENDPOINT "$eni_ep"

  echo "4/7 ALERT logs to CloudWatch Logs ($LOG_GROUP, 1 day)"
  aws logs create-log-group --log-group-name "$LOG_GROUP" --tags "Project=$TAG"
  save LOG_GROUP "$LOG_GROUP"
  aws logs put-retention-policy --log-group-name "$LOG_GROUP" --retention-in-days 1
  aws network-firewall update-logging-configuration --firewall-name "${TAG}-fw" --logging-configuration \
    "{\"LogDestinationConfigs\":[{\"LogType\":\"ALERT\",\"LogDestinationType\":\"CloudWatchLogs\",\"LogDestination\":{\"logGroup\":\"$LOG_GROUP\"}}]}" >/dev/null

  echo "5/7 THREE route tables: app → firewall, firewall → internet, and internet → firewall → app"
  rt_app=$(aws ec2 create-route-table --vpc-id "$vpc" --tag-specifications "$(tags route-table ${TAG}-app)" \
    --query RouteTable.RouteTableId --output text)
  save RT_APP "$rt_app"
  aws ec2 create-route --route-table-id "$rt_app" --destination-cidr-block 0.0.0.0/0 --vpc-endpoint-id "$eni_ep" >/dev/null
  aws ec2 associate-route-table --route-table-id "$rt_app" --subnet-id "$app_sub" >/dev/null

  rt_fw=$(aws ec2 create-route-table --vpc-id "$vpc" --tag-specifications "$(tags route-table ${TAG}-firewall)" \
    --query RouteTable.RouteTableId --output text)
  save RT_FW "$rt_fw"
  aws ec2 create-route --route-table-id "$rt_fw" --destination-cidr-block 0.0.0.0/0 --gateway-id "$igw" >/dev/null
  aws ec2 associate-route-table --route-table-id "$rt_fw" --subnet-id "$fw_sub" >/dev/null

  # The one everybody forgets: replies arrive at the internet gateway and must ALSO pass the firewall.
  rt_edge=$(aws ec2 create-route-table --vpc-id "$vpc" --tag-specifications "$(tags route-table ${TAG}-igw-edge)" \
    --query RouteTable.RouteTableId --output text)
  save RT_EDGE "$rt_edge"
  aws ec2 create-route --route-table-id "$rt_edge" --destination-cidr-block "$APP_CIDR" --vpc-endpoint-id "$eni_ep" >/dev/null
  assoc=$(aws ec2 associate-route-table --route-table-id "$rt_edge" --gateway-id "$igw" --query AssociationId --output text)
  save EDGE_ASSOC "$assoc"

  echo "6/7 IAM role for Systems Manager and a security group with no inbound rules"
  role="${TAG}-ssm-role"
  aws iam create-role --role-name "$role" --tags "Key=Project,Value=$TAG" --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
  save ROLE "$role"
  aws iam attach-role-policy --role-name "$role" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
  aws iam create-instance-profile --instance-profile-name "$role" >/dev/null
  aws iam add-role-to-instance-profile --instance-profile-name "$role" --role-name "$role"
  sleep 15 # new instance profiles need a moment
  sg=$(aws ec2 create-security-group --vpc-id "$vpc" --group-name "${TAG}-app-sg" \
    --description "Lab 11.4 app: no inbound, all outbound (the firewall decides)" \
    --tag-specifications "$(tags security-group ${TAG}-app-sg)" --query GroupId --output text)
  save SG "$sg"

  echo "7/7 One t3.micro in the app subnet"
  inst=$(aws ec2 run-instances --instance-type t3.micro --subnet-id "$app_sub" --security-group-ids "$sg" \
    --image-id resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
    --associate-public-ip-address --iam-instance-profile "Name=$role" --metadata-options HttpTokens=required \
    --tag-specifications "$(tags instance ${TAG}-reviews-service)" --query 'Instances[0].InstanceId' --output text)
  save INSTANCE "$inst"
  aws ec2 wait instance-status-ok --instance-ids "$inst"
  echo "✅ Live. Next: ./nfw-lab.sh test   💰 and ./cleanup.sh when you finish."
}

run_tests() {
  load
  [ -n "${INSTANCE:-}" ] || { echo "Run ./nfw-lab.sh live first."; exit 1; }
  cat > "$CLI_DIR/.tests.json" <<'JSON'
{"commands": [
  "t() { n=$1; shift; c=$(curl -s -o /dev/null -m 8 -w '%{http_code}' \"$@\"); r=$?; echo \"$n | http=$c | curl_exit=$r\"; }",
  "t '1 allowed domain      ' https://github.com",
  "t '2 AWS API             ' https://sts.ap-south-1.amazonaws.com",
  "t '3 unknown domain      ' https://example.com",
  "t '4 plain HTTP, port 80 ' http://example.com",
  "t '5 TLS on port 8443    ' https://github.com:8443",
  "IP=$(getent ahostsv4 example.com | awk 'NR==1{print $1}')",
  "t '6 lie in the SNI      ' -k --resolve github.com:443:$IP https://github.com"
]}
JSON
  local cmd
  cmd=$(aws ssm send-command --instance-ids "$INSTANCE" --document-name AWS-RunShellScript \
    --parameters "file://$CLI_DIR/.tests.json" --query Command.CommandId --output text)
  aws ssm wait command-executed --command-id "$cmd" --instance-id "$INSTANCE" || true
  aws ssm get-command-invocation --command-id "$cmd" --instance-id "$INSTANCE" \
    --query StandardOutputContent --output text
  echo "curl_exit=28 means timeout: the firewall dropped it. Read solutions.md for test 6."
}
# Expected (http codes can vary, curl_exit is what matters):
#   1 and 2: curl_exit=0   3, 4 and 5: curl_exit=28
#   6: anything EXCEPT 28. The packets reached example.com's server although it is not on the list.

read_logs() {
  load
  [ -n "${LOG_GROUP:-}" ] || { echo "Run ./nfw-lab.sh live first."; exit 1; }
  aws logs filter-log-events --log-group-name "$LOG_GROUP" --query 'events[].message' --output json > "$CLI_DIR/alerts.json"
  python3 "$CLI_DIR/alert_report.py" "$CLI_DIR/alerts.json"
}

case "${1:-}" in
  policy) make_policy ;;
  live)   go_live ;;
  test)   run_tests ;;
  logs)   read_logs ;;
  *)      sed -n '2,12p' "$0"; exit 1 ;;
esac
