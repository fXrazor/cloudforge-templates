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

variable "bucket_name" {
  type        = string
  description = "Globally unique Cloud Storage bucket name."
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9_-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "Use 3-63 lowercase letters, digits, hyphens and underscores."
  }
}

variable "reader_member" {
  type        = string
  description = "Principal allowed to read objects, with its type prefix. Empty grants nobody extra."
  default     = ""
}

variable "noncurrent_days" {
  type        = number
  description = "Days an overwritten or deleted object version is kept."
  default     = 30
}
