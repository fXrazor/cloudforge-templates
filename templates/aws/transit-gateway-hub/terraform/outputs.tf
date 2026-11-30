output "transit_gateway_id" {
  description = "Attach VPCs in other accounts to this transit gateway after accepting the RAM share."
  value       = aws_ec2_transit_gateway.hub.id
}

output "spoke_route_table_id" {
  description = "Associate new spoke attachments with this route table, and propagate them to the platform table."
  value       = aws_ec2_transit_gateway_route_table.spokes.id
}

output "platform_route_table_id" {
  description = "Route table for the shared services and egress attachments."
  value       = aws_ec2_transit_gateway_route_table.platform.id
}

output "spoke_vpc_ids" {
  description = "Spoke VPC IDs, by name."
  value       = { for k, v in aws_vpc.spoke : k => v.id }
}

output "endpoint_zone_ids" {
  description = "Private hosted zones to associate with new spoke VPCs so they use the central endpoints."
  value       = { for k, v in aws_route53_zone.service : k => v.zone_id }
}
