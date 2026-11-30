variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "org_id" {
  description = "Numeric ID of the Google Cloud organisation whose logs are collected."
  type        = string
}

variable "project_id" {
  description = "ID of the central logging project that holds the buckets, topic and alerts."
  type        = string
}

variable "region" {
  description = "Region for the archive bucket and encryption key."
  type        = string
  default     = "europe-west2"
}

variable "log_location" {
  description = "Location of the log buckets: global, or a region such as europe-west2 for data residency."
  type        = string
  default     = "global"
}

variable "archive_bucket_name" {
  description = "Globally unique name of the Cloud Storage bucket that keeps a long-term copy of audit logs."
  type        = string
}

variable "audit_retention_days" {
  description = "Days audit logs stay searchable in the audit log bucket."
  type        = number
  default     = 400
}

variable "platform_retention_days" {
  description = "Days platform (non-audit) logs stay searchable."
  type        = number
  default     = 30
}

variable "archive_retention_years" {
  description = "Years the archive bucket keeps audit logs. Objects cannot be deleted sooner."
  type        = number
  default     = 7
}

variable "monitored_projects" {
  description = "Project IDs added to this project's monitoring scope so their metrics are visible here."
  type        = list(string)
  default     = []
}

variable "alert_email" {
  description = "Email for security alerts raised by the log-based rules."
  type        = string
}

variable "siem_subscriber" {
  description = "Service account (serviceAccount:...) of a SIEM that pulls logs from the export topic. Leave blank to skip."
  type        = string
  default     = ""
}

variable "auditors_group" {
  description = "Email of the Google group that may read the audit log view. Leave blank to skip."
  type        = string
  default     = ""
}
