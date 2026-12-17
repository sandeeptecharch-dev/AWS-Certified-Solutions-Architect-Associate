#!/usr/bin/env bash
# Lab 2: run "ping google.com" and "what is my public IP?" on private instance B, with no SSH,
# using SSM Run Command. Before the NAT, B cannot reach SSM at all (that is the proof it has no
# internet). After the NAT, B registers and its public IP equals the NAT's Elastic IP.
# FREE (Run Command has no charge for this use).
set -euo pipefail
STATE_FILE="$(dirname "$0")/.lab26.env"
# shellcheck source=/dev/null
source "$STATE_FILE"

echo "Waiting up to 10 minutes for instance B ($INST_B) to appear in SSM..."
for _ in $(seq 1 40); do
  PING=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$INST_B" \
    --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || true)
  [[ "$PING" == "Online" ]] && break
  sleep 15
done
if [[ "$PING" != "Online" ]]; then
  echo "❌ B is not online in SSM. It has no route to the internet (no NAT yet?), so the agent can't call home."
  echo "   This is the expected result BEFORE add-nat.sh."
  exit 1
fi

CMD_ID=$(aws ssm send-command --instance-ids "$INST_B" --document-name AWS-RunShellScript \
  --comment "lab 2.6 NAT test" \
  --parameters '{"commands":["ping -c 3 google.com","echo Outbound IP seen by the internet: $(curl -s https://checkip.amazonaws.com)"]}' \
  --query Command.CommandId --output text)
sleep 8
aws ssm wait command-executed --command-id "$CMD_ID" --instance-id "$INST_B" || true
aws ssm get-command-invocation --command-id "$CMD_ID" --instance-id "$INST_B" \
  --query StandardOutputContent --output text
echo "NAT Elastic IP: ${NAT_EIP:-<run add-nat.sh first>}"
# Expected:
#   3 packets transmitted, 3 received, 0% packet loss ...
#   Outbound IP seen by the internet: 13.235.40.10
#   NAT Elastic IP: 13.235.40.10          <- same address: traffic left through the NAT
