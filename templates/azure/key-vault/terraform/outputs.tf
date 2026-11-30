output "vault_uri" {
  description = "URI applications use to read secrets."
  value       = azurerm_key_vault.main.vault_uri
}

output "vault_id" {
  description = "Resource ID of the vault, for role assignments and private endpoints."
  value       = azurerm_key_vault.main.id
}
