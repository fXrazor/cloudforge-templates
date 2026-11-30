output "url" {
  description = "HTTPS address of the app."
  value       = "https://${azurerm_container_app.web.ingress[0].fqdn}"
}
