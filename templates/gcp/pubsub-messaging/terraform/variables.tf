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

variable "ack_deadline_seconds" {
  type        = number
  description = "Seconds a subscriber has to acknowledge a message before it is redelivered."
  default     = 30
}

variable "max_delivery_attempts" {
  type        = number
  description = "Deliveries before a message moves to the dead-letter topic (5 to 100)."
  default     = 5
}
