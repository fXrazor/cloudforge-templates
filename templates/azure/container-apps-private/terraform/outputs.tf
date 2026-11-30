output "app_fqdn" {
  description = "Private host name of the app, reachable from the virtual network and anything peered to it."
  value       = azurerm_container_app.api.ingress[0].fqdn
}

output "registry_login_server" {
  description = "Push images here from a machine that can reach the private endpoint."
  value       = azurerm_container_registry.main.login_server
}
