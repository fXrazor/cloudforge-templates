output "hub_vnet_id" {
  description = "Resource ID of the hub virtual network."
  value       = azurerm_virtual_network.hub.id
}

output "spoke_vnet_ids" {
  description = "Resource IDs of the spoke virtual networks, by name."
  value       = { for k, v in azurerm_virtual_network.spoke : k => v.id }
}

output "dns_resolver_inbound_ip" {
  description = "Point on-premises conditional forwarders for Azure names at this address."
  value       = azurerm_private_dns_resolver_inbound_endpoint.hub.ip_configurations[0].private_ip_address
}

output "private_dns_zone_ids" {
  description = "Private Link DNS zone IDs, for private endpoints created in the spokes."
  value       = { for k, v in azurerm_private_dns_zone.private_link : k => v.id }
}

output "log_analytics_workspace_id" {
  description = "Workspace that receives platform logs."
  value       = azurerm_log_analytics_workspace.platform.id
}
