output "servicebus_namespace" {
  description = "Fully qualified namespace producers connect to with Microsoft Entra authentication."
  value       = "${azurerm_servicebus_namespace.main.name}.servicebus.windows.net"
}

output "producer_identity_client_id" {
  description = "Client ID of the identity producers use to send messages."
  value       = azurerm_user_assigned_identity.producer.client_id
}

output "function_app_name" {
  description = "Deploy the worker code here with func azure functionapp publish."
  value       = azurerm_function_app_flex_consumption.worker.name
}
