variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "region" {
  description = "AWS Region for the service network."
  type        = string
  default     = "eu-west-2"
}

variable "services_cidr" {
  description = "Address range of the VPC the Lambda services run in (a /24 or larger)."
  type        = string
  default     = "10.110.240.0/24"
}

variable "consumer_vpcs" {
  description = "Consumer VPCs to create and connect, by short name, with their address ranges (a /20 or larger each)."
  type        = map(string)
  default = {
    web     = "10.110.0.0/20"
    reports = "10.110.16.0/20"
  }
}

variable "services" {
  description = "Services to publish on the network, by short name. Each gets its own Lambda function with stable and canary aliases."
  type        = list(string)
  default     = ["orders", "inventory"]
}

variable "canary_percent" {
  description = "Share of traffic, 0-100, sent to each service's canary alias."
  type        = number
  default     = 0
}

variable "allowed_account_ids" {
  description = "Other AWS account IDs whose roles may call the services. This account is always allowed."
  type        = list(string)
  default     = []
}

variable "share_principals" {
  description = "Organisation, OU or account ARNs/IDs the service network is shared with through RAM."
  type        = list(string)
  default     = []
}

variable "create_test_client" {
  description = "Create a small instance in the first consumer VPC, reachable with Session Manager, for calling the services."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Days access logs and flow logs are kept."
  type        = number
  default     = 30
}
