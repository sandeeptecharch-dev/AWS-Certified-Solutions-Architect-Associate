#!/usr/bin/env bash
# Lab 2: run 3 checks on private instance B with SSM Run Command (no SSH, no public IP):
#   1. Where does ssm.<region>.amazonaws.com resolve?  (private 10.0.x.x = interface endpoint + private DNS)
#   2. Can B download s3://<lab bucket>/hello.txt?     (works only after the S3 gateway endpoint)
#   3. Can B reach the internet?                       (must ALWAYS time out: no IGW, no NAT)
# FREE (Run Command has no charge for this use; data through the interface endpoints is a few KB).
set -euo pipefail
STATE_FILE="$(dirname "$0")/.lab28.env"
# shellcheck source=/dev/null
source "$STATE_FILE"

echo "Waiting up to 8 minutes for instance B ($INST_B) to be Online in SSM..."
PING=""
for _ in $(seq 1 32); do
  PING=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$INST_B" \
    --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || true)
  [[ "$PING" == "Online" ]] && break
  sleep 15
done
if [[ "$PING" != "Online" ]]; then
  echo "❌ B is not Online in SSM. It has no path to the SSM service (no IGW, no NAT, no SSM endpoints yet)."
  echo "   This is the EXPECTED result before add-ssm-endpoints.sh."
  exit 1
fi

# Short timeouts and 1 attempt so a missing path fails in seconds, not minutes.
CMDS=$(cat <<JSON
{"commands":[
 "echo '--- 1. DNS ---'",
 "getent hosts ssm.${AWS_REGION}.amazonaws.com",
 "echo '--- 2. S3 ---'",
 "AWS_MAX_ATTEMPTS=1 aws s3 cp s3://${BUCKET}/hello.txt - --region ${AWS_REGION} --cli-connect-timeout 5 --cli-read-timeout 5 && echo 'S3: OK (private path)' || echo 'S3: FAILED (no path to S3)'",
 "echo '--- 3. Internet ---'",
 "curl -s -m 5 https://checkip.amazonaws.com && echo 'internet: REACHABLE (unexpected!)' || echo 'internet: TIMEOUT (expected: no IGW, no NAT)'"
]}
JSON
)
CMD_ID=$(aws ssm send-command --instance-ids "$INST_B" --document-name AWS-RunShellScript \
  --comment "lab 2.8 endpoint test" --parameters "$CMDS" --query Command.CommandId --output text)
sleep 10
aws ssm wait command-executed --command-id "$CMD_ID" --instance-id "$INST_B" 2>/dev/null || true
aws ssm get-command-invocation --command-id "$CMD_ID" --instance-id "$INST_B" \
  --query StandardOutputContent --output text
# Expected AFTER add-ssm-endpoints.sh, BEFORE add-s3-gateway-endpoint.sh:
#   --- 1. DNS ---       10.0.16.40   ssm.ap-south-1.amazonaws.com
#   --- 2. S3 ---        S3: FAILED (no path to S3)
#   --- 3. Internet ---  internet: TIMEOUT (expected: no IGW, no NAT)
# Expected AFTER add-s3-gateway-endpoint.sh:
#   --- 2. S3 ---        Hello from ShopFast lesson 2.8 - you reached S3 privately!
#                        S3: OK (private path)
