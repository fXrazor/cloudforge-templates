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
  default     = "10.60.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "Enter a valid IPv4 CIDR block."
  }
}

variable "certificate_arn" {
  type        = string
  description = "ARN of an issued ACM certificate in the same Region for the HTTPS listener."
}

variable "image" {
  type        = string
  description = "Container image the service runs."
  default     = "public.ecr.aws/nginx/nginx:stable"
}

variable "container_port" {
  type        = number
  description = "Port the container listens on."
  default     = 80
}

variable "desired_count" {
  type        = number
  description = "Tasks running normally. Two or more spreads them across zones."
  default     = 2
}

variable "max_count" {
  type        = number
  description = "Most tasks the service scales out to."
  default     = 6
}

variable "task_cpu" {
  type        = number
  description = "CPU units per task (1024 is one vCPU)."
  default     = 512
}

variable "task_memory" {
  type        = number
  description = "Memory per task in MiB."
  default     = 1024
}
