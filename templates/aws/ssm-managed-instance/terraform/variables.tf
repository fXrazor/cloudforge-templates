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

variable "vpc_cidr" {
  type        = string
  description = "Private IPv4 range of the VPC."
  default     = "10.40.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "Enter a valid IPv4 CIDR block."
  }
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type."
  default     = "t3.micro"
}
