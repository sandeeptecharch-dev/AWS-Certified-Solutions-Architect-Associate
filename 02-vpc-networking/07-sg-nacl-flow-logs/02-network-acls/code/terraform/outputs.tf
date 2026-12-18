output "vpc_id" {
  description = "VPC ID."
  value       = aws_vpc.this.id
}

output "nacl_ids" {
  description = "NACL ID per tier."
  value       = { for k, n in aws_network_acl.tier : k => n.id }
}

output "rule_count" {
  description = "Inbound / outbound rule count per NACL (default quota: 20 each way)."
  value = { for t in local.tiers : t => {
    inbound  = length([for r in local.rules : r if r.nacl == t && !r.egress])
    outbound = length([for r in local.rules : r if r.nacl == t && r.egress])
  } }
}

output "rules_readable" {
  description = "Every rule in evaluation order, for reviews."
  value = [for r in local.rules :
    format("%-6s %-3s %5d %-5s %-4s %-15s %s", r.nacl, r.egress ? "OUT" : "IN", r.num, r.action, r.proto == "-1" ? "ALL" : "TCP", r.cidr, r.proto == "-1" ? "all ports" : "${r.from}-${r.to}")
  ]
}
