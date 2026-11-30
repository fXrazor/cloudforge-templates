variable "prefix" {
  type        = string
  description = "Short word added to the start of every resource name."
  default     = "cloudforge"
}

variable "region" {
  type        = string
  description = "AWS Region every resource is created in."
  default     = "eu-west-2"
}

variable "bucket_suffix" {
  type        = string
  description = "Text added to every bucket name to make it globally unique, such as your account ID."
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{2,30}$", var.bucket_suffix))
    error_message = "Use 3-31 lowercase letters, digits and hyphens."
  }
}

variable "crawler_schedule" {
  type        = string
  description = "When the crawler refreshes table definitions, as an AWS cron expression."
  default     = "cron(0 3 * * ? *)"
}

variable "raw_retention_days" {
  type        = number
  description = "Days raw files are kept before they are deleted."
  default     = 365
}

variable "query_scan_limit_gb" {
  type        = number
  description = "Largest amount of data one Athena query may scan, in GB. It caps the cost of a runaway query."
  default     = 10
}
