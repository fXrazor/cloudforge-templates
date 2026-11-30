output "api_url" {
  description = "Public HTTPS address of the API."
  value       = "https://${azurerm_linux_web_app.api.default_hostname}"
}

output "cosmos_endpoint" {
  description = "Cosmos DB endpoint, reachable only through the private endpoint."
  value       = azurerm_cosmosdb_account.main.endpoint
}
