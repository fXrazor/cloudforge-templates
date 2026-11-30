output "gateway_public_ip" {
  description = "Point each site's DNS A record at this address."
  value       = azurerm_public_ip.gateway.ip_address
}

output "gateway_fqdn" {
  description = "Azure DNS name of the gateway, for CNAME records."
  value       = azurerm_public_ip.gateway.fqdn
}

output "site_hostnames" {
  description = "Host names the gateway answers on, by site."
  value       = local.hostnames
}

output "certificate_vault" {
  description = "Key Vault holding the gateway certificate. Import your CA-issued certificate here to replace the self-signed one."
  value       = azurerm_key_vault.certs.name
}
