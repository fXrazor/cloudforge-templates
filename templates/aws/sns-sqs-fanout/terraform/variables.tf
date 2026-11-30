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

variable "subscribers" {
  type        = list(string)
  description = "One queue is created for each name. Every queue gets a copy of each message."
  default     = ["billing", "shipping"]
}

variable "max_receive_count" {
  type        = number
  description = "Failed deliveries before a message moves to the dead-letter queue."
  default     = 5
}
