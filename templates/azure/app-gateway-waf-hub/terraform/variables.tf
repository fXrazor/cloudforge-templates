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

variable "domain" {
  description = "DNS domain you control. Each site answers on <site>.<domain>."
  type        = string
}

variable "hub_cidr" {
  description = "Address range of the ingress hub virtual network (a /24 or larger)."
  type        = string
  default     = "10.90.0.0/24"
}

variable "sites" {
  description = "Sites to publish, by short name, with the address range of the spoke network that hosts each (a /24 or larger)."
  type        = map(string)
  default = {
    app = "10.90.8.0/24"
    api = "10.90.9.0/24"
  }
}

variable "waf_mode" {
  description = "Prevention blocks attacks; Detection only logs them."
  type        = string
  default     = "Prevention"
}

variable "blocked_countries" {
  description = "Two-letter country codes the WAF blocks outright."
  type        = list(string)
  default     = []
}

variable "rate_limit_per_minute" {
  description = "Requests per minute one client IP may send before the WAF blocks it."
  type        = number
  default     = 600
}

variable "min_capacity" {
  description = "Gateway instances that always run."
  type        = number
  default     = 1
}

variable "max_capacity" {
  description = "Most gateway instances autoscaling may add."
  type        = number
  default     = 4
}

variable "app_sku" {
  description = "App Service plan size for each spoke."
  type        = string
  default     = "P0v3"
}

variable "enforce_policy" {
  description = "Deny non-compliant changes instead of only reporting them."
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Email told when backends are unhealthy. Leave blank to notify nobody."
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Days gateway, WAF and app logs are kept."
  type        = number
  default     = 90
}
