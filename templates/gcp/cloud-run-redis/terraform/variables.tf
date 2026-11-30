variable "prefix" {
  type        = string
  description = "Short word added to the start of every resource name."
  default     = "cloudforge"
}

variable "project_id" {
  type        = string
  description = "ID of the Google Cloud project the resources are created in."
}

variable "region" {
  type        = string
  description = "Google Cloud region for the resources."
  default     = "europe-west2"
}

variable "subnet_cidr" {
  type        = string
  description = "Private IPv4 range of the subnet Cloud Run sends traffic through (/26 or larger)."
  default     = "10.70.0.0/24"
  validation {
    condition     = can(cidrnetmask(var.subnet_cidr))
    error_message = "Enter a valid IPv4 CIDR block."
  }
}

variable "image" {
  type        = string
  description = "Container image Cloud Run runs."
  default     = "us-docker.pkg.dev/cloudrun/container/hello"
}

variable "redis_memory_gb" {
  type        = number
  description = "Memory size of the Redis instance in GB."
  default     = 1
}

variable "redis_tier" {
  type        = string
  description = "BASIC is a single node; STANDARD_HA adds a replica in another zone with automatic failover."
  default     = "STANDARD_HA"
}

variable "max_instances" {
  type        = number
  description = "Most Cloud Run instances that run at once."
  default     = 10
}

variable "allow_public" {
  type        = bool
  description = "Allow unauthenticated calls to the service."
  default     = false
}
