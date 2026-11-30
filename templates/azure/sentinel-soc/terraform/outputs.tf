output "workspace_id" {
  description = "Resource ID of the Sentinel workspace."
  value       = azurerm_log_analytics_workspace.soc.id
}

output "workspace_customer_id" {
  description = "Workspace ID (GUID) agents and connectors use."
  value       = azurerm_log_analytics_workspace.soc.workspace_id
}

output "windows_dcr_id" {
  description = "Data collection rule to associate with Windows machines outside the policy scope."
  value       = azurerm_monitor_data_collection_rule.windows_security.id
}

output "linux_dcr_id" {
  description = "Data collection rule to associate with Linux machines outside the policy scope."
  value       = azurerm_monitor_data_collection_rule.linux_syslog.id
}
