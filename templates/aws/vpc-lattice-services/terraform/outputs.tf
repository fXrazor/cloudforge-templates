output "service_network_arn" {
  description = "ARN of the service network, for associating VPCs in other accounts after they accept the RAM share."
  value       = aws_vpclattice_service_network.main.arn
}

output "service_urls" {
  description = "HTTPS address of each service, reachable from any associated VPC with a SigV4-signed request."
  value       = { for k, s in aws_vpclattice_service.main : k => "https://${s.dns_entry[0].domain_name}" }
}

output "test_client_id" {
  description = "Instance to connect to with aws ssm start-session when create_test_client is On."
  value       = var.create_test_client ? aws_instance.client[0].id : null
}
