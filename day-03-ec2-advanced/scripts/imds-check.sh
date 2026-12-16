#!/usr/bin/env bash
# Day 4 - Does every car's info screen need a PIN? (IMDSv2 enforcement)
# Lists every instance and its metadata settings. With "enforce", sets http-tokens=required
# on Day 4 lab cars only (Project=day04-city), so you never touch other people's servers.
# Usage: bash imds-check.sh             # report, read-only
#        bash imds-check.sh enforce     # require IMDSv2 on Day 4 lab cars
#        bash imds-check.sh account     # show the Region's account-level IMDS defaults
set -euo pipefail
R=${AWS_REGION:-$(aws configure get region || true)}; R=${R:-us-east-1}
case "${1:-report}" in
report)
  aws ec2 describe-instances --region "$R" --filters Name=instance-state-name,Values=running,stopped --output table \
    --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,Id:InstanceId,Tokens:MetadataOptions.HttpTokens,HopLimit:MetadataOptions.HttpPutResponseHopLimit,Endpoint:MetadataOptions.HttpEndpoint,Tags:MetadataOptions.InstanceMetadataTags}"
  echo "Tokens=optional means IMDSv1 still works: fix with 'enforce' or modify-instance-metadata-options." ;;
enforce)
  for ID in $(aws ec2 describe-instances --region "$R" --filters Name=tag:Project,Values=day04-city \
                Name=instance-state-name,Values=running,stopped --query "Reservations[].Instances[].InstanceId" --output text); do
    aws ec2 modify-instance-metadata-options --region "$R" --instance-id "$ID" \
      --http-tokens required --http-endpoint enabled >/dev/null
    echo "IMDSv2 required on $ID"
  done ;;
account)
  aws ec2 get-instance-metadata-defaults --region "$R"
  echo "Set for the whole Region: aws ec2 modify-instance-metadata-defaults --http-tokens required --http-put-response-hop-limit 2" ;;
*) echo "Unknown command $1" >&2; exit 1 ;;
esac
