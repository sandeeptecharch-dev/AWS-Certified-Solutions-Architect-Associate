output "vpc_ids" {
  description = "VPC IDs by name."
  value       = { for k, v in aws_vpc.this : k => v.id }
}

output "peering_ids" {
  description = "Peering connection IDs."
  value       = { for k, v in aws_vpc_peering_connection.this : k => v.id }
}

output "test_eni_ids" {
  description = "Test ENIs (use as Reachability Analyzer source/destination)."
  value       = { for k, v in aws_network_interface.test : k => v.id }
}

output "reachability_commands" {
  description = "Copy-paste commands for Lab 1 (each analysis costs $0.10)."
  value = var.create_test_enis ? join("\n", [
    "# 1) payments -> shared (direct peering: expect true)",
    "P1=$(aws ec2 create-network-insights-path --source ${aws_network_interface.test["payments"].id} --destination ${aws_network_interface.test["shared"].id} --protocol tcp --destination-port 443 --query NetworkInsightsPath.NetworkInsightsPathId --output text)",
    "# 2) payments -> prod (only via shared: expect false, peering is not transitive)",
    "P2=$(aws ec2 create-network-insights-path --source ${aws_network_interface.test["payments"].id} --destination ${aws_network_interface.test["prod"].id} --protocol tcp --destination-port 443 --query NetworkInsightsPath.NetworkInsightsPathId --output text)",
    "for P in $P1 $P2; do aws ec2 start-network-insights-analysis --network-insights-path-id $P --query NetworkInsightsAnalysis.NetworkInsightsAnalysisId --output text; done",
    "sleep 60; aws ec2 describe-network-insights-analyses --query 'NetworkInsightsAnalyses[].[NetworkInsightsPathId,Status,NetworkPathFound]' --output text",
  ]) : "create_test_enis = false"
}
