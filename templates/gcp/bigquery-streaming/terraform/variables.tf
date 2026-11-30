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
  description = "Google Cloud region for regional resources."
  default     = "europe-west2"
}

variable "dataset_location" {
  type        = string
  description = "BigQuery location: a multi-region (EU, US) or a region."
  default     = "EU"
}

variable "partition_expiration_days" {
  type        = number
  description = "Days each daily partition of event data is kept."
  default     = 400
}

variable "analyst_member" {
  type        = string
  description = "Principal allowed to query the dataset, with its type prefix. Empty grants nobody extra."
  default     = ""
}

variable "notification_channels" {
  type        = list(string)
  description = "Existing Cloud Monitoring notification channels for the dead-letter alert."
  default     = []
}
