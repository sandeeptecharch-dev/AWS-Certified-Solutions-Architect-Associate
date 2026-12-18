#!/usr/bin/env bash
# Lab 2 (2.7): break and fix a network ACL on the web server's public subnet.
# Needs the Lab 1 base (../../01-security-groups/code/cli/create-sg-lab.sh) and its .lab27.env.
# FREE: NACLs cost nothing (the Lab 1 instances keep running: free tier or ~$0.03/hour).
#
# Steps (run in order, test with curl after each one):
#   ./nacl-lab.sh broken      custom NACL: inbound 80 from your IP, NO outbound ephemeral ports  -> curl hangs
#   ./nacl-lab.sh fix         add outbound 1024-65535                                            -> curl works
#   ./nacl-lab.sh deny-late   add DENY your IP at rule 200 (after the allow at 100)              -> curl still works
#   ./nacl-lab.sh deny-first  add DENY your IP at rule 50 (before the allow)                     -> curl hangs
#   ./nacl-lab.sh show        print the rules in evaluation order
#   ./nacl-lab.sh restore     put the subnet back on the default NACL and delete the custom one
set -euo pipefail
STATE_FILE="$(cd "$(dirname "$0")/../../../01-security-groups/code/cli" && pwd)/.lab27.env"
# shellcheck source=/dev/null
source "$STATE_FILE"
export AWS_REGION
TAG_PROJECT="shopfast-lab27"

entry() { # entry <in|out> <rule> <allow|deny> <cidr> [from to]   (TCP if ports given, else all traffic)
  local dir=$1 num=$2 action=$3 cidr=$4 flag=--ingress
  [[ "$dir" == "out" ]] && flag=--egress
  if [[ $# -ge 6 ]]; then
    aws ec2 create-network-acl-entry --network-acl-id "$NACL_ID" "$flag" --rule-number "$num" \
      --protocol 6 --port-range "From=$5,To=$6" --cidr-block "$cidr" --rule-action "$action"
  else
    aws ec2 create-network-acl-entry --network-acl-id "$NACL_ID" "$flag" --rule-number "$num" \
      --protocol -1 --cidr-block "$cidr" --rule-action "$action"
  fi
  echo "  + $dir rule $num $action $cidr ${5:-all}${6:+-$6}"
}

current_assoc() {
  aws ec2 describe-network-acls --filters Name=association.subnet-id,Values="$SUBNET_PUBLIC" \
    --query "NetworkAcls[0].Associations[?SubnetId=='${SUBNET_PUBLIC}'].NetworkAclAssociationId" --output text
}

case "${1:-}" in
  broken)
    NACL_ID=$(aws ec2 create-network-acl --vpc-id "$VPC" \
      --tag-specifications "ResourceType=network-acl,Tags=[{Key=Name,Value=${TAG_PROJECT}-public-nacl},{Key=Project,Value=$TAG_PROJECT}]" \
      --query NetworkAcl.NetworkAclId --output text)
    echo "NACL_ID=$NACL_ID" >> "$STATE_FILE"
    echo "Created $NACL_ID (deny-all until rules are added). Adding rules first, associating last:"
    entry in 100 allow "${MY_IP}/32" 80 80                 # your laptop -> web
    entry in 110 allow 0.0.0.0/0 1024 65535                # replies to the web server's own calls (SSM on 443)
    entry out 100 allow 0.0.0.0/0 443 443                  # web -> SSM / AWS APIs
    # Deliberately missing: outbound 1024-65535 = the replies to your curl!
    aws ec2 replace-network-acl-association --association-id "$(current_assoc)" --network-acl-id "$NACL_ID" >/dev/null
    echo "Associated with the public subnet. Now run: curl -m 5 http://$WEB_PUBLIC_IP/   (expect a timeout)"
    ;;
  fix)
    entry out 110 allow 0.0.0.0/0 1024 65535
    echo "Now run: curl -m 5 http://$WEB_PUBLIC_IP/   (expect 'ShopFast web OK')"
    ;;
  deny-late)
    entry in 200 deny "${MY_IP}/32"
    echo "Rule 100 (allow) is checked before 200 (deny). curl should STILL work."
    ;;
  deny-first)
    entry in 50 deny "${MY_IP}/32"
    echo "Rule 50 (deny) now matches first. curl should time out within seconds."
    ;;
  show)
    aws ec2 describe-network-acls --network-acl-ids "$NACL_ID" --output table \
      --query 'NetworkAcls[0].Entries | sort_by(@, &RuleNumber)[].[Egress,RuleNumber,RuleAction,Protocol,CidrBlock,PortRange.From,PortRange.To]'
    ;;
  restore)
    DEFAULT_NACL=$(aws ec2 describe-network-acls --filters Name=vpc-id,Values="$VPC" Name=default,Values=true \
      --query 'NetworkAcls[0].NetworkAclId' --output text)
    aws ec2 replace-network-acl-association --association-id "$(current_assoc)" --network-acl-id "$DEFAULT_NACL" >/dev/null
    aws ec2 delete-network-acl --network-acl-id "$NACL_ID"
    sed -i.bak '/^NACL_ID=/d' "$STATE_FILE" && rm -f "$STATE_FILE.bak"
    echo "Public subnet is back on the default NACL ($DEFAULT_NACL); $NACL_ID deleted."
    ;;
  *)
    sed -n '2,15p' "$0"; exit 1 ;;
esac
