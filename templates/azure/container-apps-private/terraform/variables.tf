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

variable "address_space" {
  type        = string
  description = "Private IPv4 range of the virtual network (/22 or larger)."
  default     = "10.50.0.0/22"
  validation {
    condition     = can(cidrnetmask(var.address_space)) && tonumber(split("/", var.address_space)[1]) <= 22
    error_message = "Enter a valid IPv4 CIDR block of /22 or larger."
  }
}

variable "registry_name" {
  type        = string
  description = "Globally unique container registry name (5-50 letters and digits)."
  validation {
    condition     = can(regex("^[a-zA-Z0-9]{5,50}$", var.registry_name))
    error_message = "Use 5-50 letters and digits."
  }
}

variable "vault_name" {
  type        = string
  description = "Globally unique Key Vault name."
  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$", var.vault_name))
    error_message = "Use 3-24 letters, digits and hyphens, starting with a letter."
  }
}

variable "image" {
  type        = string
  description = "Container image the app runs until you push your own to the registry."
  default     = "mcr.microsoft.com/k8se/quickstart:latest"
}

variable "min_replicas" {
  type        = number
  description = "Replicas always running. Two or more keeps the app available during a zone failure."
  default     = 2
}

variable "max_replicas" {
  type        = number
  description = "Most replicas the app scales out to."
  default     = 10
}

variable "log_retention_days" {
  type        = number
  description = "Days logs are kept."
  default     = 30
}
