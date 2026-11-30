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

variable "image" {
  type        = string
  description = "Container image the app runs."
  default     = "mcr.microsoft.com/k8se/quickstart:latest"
}

variable "target_port" {
  type        = number
  description = "Port the container listens on."
  default     = 80
}

variable "max_replicas" {
  type        = number
  description = "Most replicas the app scales out to under load."
  default     = 3
}
