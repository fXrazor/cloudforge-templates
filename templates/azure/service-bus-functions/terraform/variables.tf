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

variable "namespace_name" {
  type        = string
  description = "Globally unique Service Bus namespace name."
  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{4,48}[a-zA-Z0-9]$", var.namespace_name))
    error_message = "Use 6-50 letters, digits and hyphens, starting with a letter."
  }
}

variable "storage_account_name" {
  type        = string
  description = "Globally unique storage account name for the function app."
  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "Use 3-24 lowercase letters and digits."
  }
}

variable "queue_name" {
  type        = string
  description = "Name of the queue producers send work to."
  default     = "orders"
}

variable "max_delivery_count" {
  type        = number
  description = "Deliveries before a message moves to the dead-letter queue."
  default     = 10
}

variable "alert_email" {
  type        = string
  description = "Email address that receives alerts. Empty creates the alerts without a recipient."
  default     = ""
}

variable "maximum_instances" {
  type        = number
  description = "Most function instances that run at once."
  default     = 40
}
