variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "region" {
  description = "Home AWS Region for the organisation trail and central backup vault."
  type        = string
  default     = "eu-west-2"
}

variable "dr_region" {
  description = "Second AWS Region that holds a copy of every backup."
  type        = string
  default     = "eu-west-1"
}

variable "allowed_regions" {
  description = "Regions member accounts may use. Global services such as IAM and CloudFront are always allowed."
  type        = list(string)
  default     = ["eu-west-2", "eu-west-1"]
}

variable "trail_bucket_name" {
  description = "Globally unique name of the S3 bucket that stores the organisation CloudTrail."
  type        = string
}

variable "backup_tag_value" {
  description = "Resources tagged backup=<this value> in member accounts are backed up daily."
  type        = string
  default     = "daily"
}

variable "backup_retention_days" {
  description = "Days daily backups are kept in each member account."
  type        = number
  default     = 35
}

variable "copy_retention_days" {
  description = "Days the central and DR copies of each backup are kept."
  type        = number
  default     = 90
}

variable "required_tags" {
  description = "Tag keys the tag policy standardises, such as owner and cost-centre."
  type        = list(string)
  default     = ["owner", "cost-centre", "environment"]
}

variable "security_email" {
  description = "Email told about root sign-ins and organisation changes. Leave blank to notify nobody."
  type        = string
  default     = ""
}

variable "trail_log_retention_days" {
  description = "Days CloudTrail events stay in CloudWatch Logs for searching (the S3 copy is kept longer)."
  type        = number
  default     = 90
}
