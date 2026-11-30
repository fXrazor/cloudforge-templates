variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "location" {
  description = "Azure region for the hub and spokes."
  type        = string
  default     = "uksouth"
}

variable "hub_cidr" {
  description = "Address range of the hub virtual network (a /22 or larger)."
  type        = string
  default     = "10.80.0.0/22"
}

variable "spokes" {
  description = "Spoke networks to create, by short name, with their address ranges (a /24 or larger each)."
  type        = map(string)
  default = {
    app  = "10.80.8.0/22"
    data = "10.80.12.0/22"
  }
}

variable "onprem_dns_servers" {
  description = "IP addresses of on-premises DNS servers that names in onprem_domains are forwarded to."
  type        = list(string)
  default     = []
}

variable "onprem_domains" {
  description = "On-premises DNS domains (ending with a dot) the resolver forwards to onprem_dns_servers."
  type        = list(string)
  default     = []
}

variable "onprem_cidrs" {
  description = "On-premises address ranges the firewall allows spokes to reach."
  type        = list(string)
  default     = []
}

variable "allowed_locations" {
  description = "Azure regions the spoke resource groups may create resources in."
  type        = list(string)
  default     = ["uksouth", "ukwest"]
}

variable "enable_firewall" {
  description = "Deploy Azure Firewall in the hub and route spoke traffic through it."
  type        = bool
  default     = false
}

variable "enable_bastion" {
  description = "Deploy a shared Azure Bastion in the hub."
  type        = bool
  default     = false
}

variable "enforce_policy" {
  description = "Deny non-compliant changes in the spokes instead of only reporting them."
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Email told about network changes in the platform. Leave blank to notify nobody."
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Days platform logs are kept."
  type        = number
  default     = 90
}
