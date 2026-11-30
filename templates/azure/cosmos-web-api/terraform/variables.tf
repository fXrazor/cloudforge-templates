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
  description = "Private IPv4 range of the virtual network."
  default     = "10.52.0.0/24"
  validation {
    condition     = can(cidrnetmask(var.address_space))
    error_message = "Enter a valid IPv4 CIDR block."
  }
}

variable "web_app_name" {
  type        = string
  description = "Globally unique web app name."
}

variable "cosmos_account_name" {
  type        = string
  description = "Globally unique Cosmos DB account name."
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,42}[a-z0-9]$", var.cosmos_account_name))
    error_message = "Use 3-44 lowercase letters, digits and hyphens."
  }
}

variable "app_sku" {
  type        = string
  description = "App Service plan size."
  default     = "P0v3"
}

variable "max_throughput" {
  type        = number
  description = "Autoscale ceiling for the container, in request units per second."
  default     = 1000
}

variable "partition_key" {
  type        = string
  description = "Partition key path of the items container."
  default     = "/tenantId"
}
