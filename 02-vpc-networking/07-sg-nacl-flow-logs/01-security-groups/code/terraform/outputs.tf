output "vpc_id" {
  description = "VPC that holds the security groups."
  value       = local.vpc_id
}

output "security_group_ids" {
  description = "Security group ID per role. Feed these to ALB, ECS services, Aurora, ElastiCache and endpoints."
  value       = { for k, sg in aws_security_group.this : k => sg.id }
}

output "rule_summary" {
  description = "Human-readable list of every rule (handy for reviews)."
  value = concat(
    [for k, r in local.ingress : "IN  ${r.sg}:${r.port} <- ${r.ref != null ? "sg-${r.ref}" : coalesce(r.cidr, "cloudfront-prefix-list")}  (${r.desc})"],
    [for k, r in local.egress : "OUT ${r.sg} -> ${r.ref != null ? "sg-${r.ref}" : r.cidr}:${r.port}  (${r.desc})"]
  )
}
