variable "prefix" {
  description = "Short name prefix for every resource, for example cf-dev."
  type        = string
  default     = "cf-dev"
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "uksouth"
}

variable "address_space" {
  description = "Virtual network address space."
  type        = string
  default     = "10.0.0.0/16"
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
