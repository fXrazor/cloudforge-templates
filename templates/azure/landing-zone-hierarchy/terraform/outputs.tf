output "root_management_group_id" {
  description = "ID of the top management group."
  value       = azurerm_management_group.root.id
}

output "management_group_ids" {
  description = "IDs of every management group, by role."
  value = {
    platform       = azurerm_management_group.platform.id
    management     = azurerm_management_group.management.id
    connectivity   = azurerm_management_group.connectivity.id
    identity       = azurerm_management_group.identity.id
    landing_zones  = azurerm_management_group.landing_zones.id
    corp           = azurerm_management_group.corp.id
    online         = azurerm_management_group.online.id
    sandbox        = azurerm_management_group.sandbox.id
    decommissioned = azurerm_management_group.decommissioned.id
  }
}

output "central_workspace_id" {
  description = "Workspace every subscription's activity log streams to."
  value       = azurerm_log_analytics_workspace.central.id
}

output "app_owner_role_id" {
  description = "Custom role to give application teams in their landing zone."
  value       = azurerm_role_definition.app_owner.role_definition_resource_id
}
