variable "prefix" {
  type        = string
  description = "Short word added to the start of every resource name."
  default     = "cloudforge"
}

variable "location" {
  type        = string
  description = "Azure region every resource is created in."
  default     = "uksouth"
}

variable "vault_name" {
  type        = string
  description = "Globally unique Key Vault name (3-24 letters, digits and hyphens)."
  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$", var.vault_name))
    error_message = "Use 3-24 letters, digits and hyphens, starting with a letter and not ending with a hyphen."
  }
}

variable "allowed_ip_ranges" {
  type        = list(string)
  description = "Public IPv4 ranges allowed to reach the vault. Empty keeps the vault reachable only from trusted Azure services."
  default     = []
}

variable "log_retention_days" {
  type        = number
  description = "Days the vault's audit logs are kept."
  default     = 30
}
