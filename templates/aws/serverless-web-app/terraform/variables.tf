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

variable "site_bucket_name" {
  type        = string
  description = "Globally unique name of the private bucket that holds the web front end."
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.site_bucket_name))
    error_message = "Use 3-63 lowercase letters, digits, dots and hyphens."
  }
}

variable "callback_urls" {
  type        = list(string)
  description = "Addresses Cognito may send users back to after sign-in. The CloudFront address is always added."
  default     = ["http://localhost:3000/"]
}

variable "price_class" {
  type        = string
  description = "CloudFront edge locations used. PriceClass_100 is North America and Europe only and costs least."
  default     = "PriceClass_100"
}

variable "log_retention_days" {
  type        = number
  description = "Days API and function logs are kept."
  default     = 30
}
