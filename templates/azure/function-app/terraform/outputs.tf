output "function_app_name" {
  description = "Name to deploy code to with func azure functionapp publish."
  value       = azurerm_function_app_flex_consumption.main.name
}

output "hostname" {
  description = "Default host name of the function app."
  value       = azurerm_function_app_flex_consumption.main.default_hostname
}
