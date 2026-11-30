variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "region" {
  description = "AWS Region for the network hub."
  type        = string
  default     = "eu-west-2"
}

variable "shared_cidr" {
  description = "Address range of the shared services VPC that hosts the central endpoints (a /20)."
  type        = string
  default     = "10.100.0.0/20"
}

variable "egress_cidr" {
  description = "Address range of the egress VPC that holds the NAT gateway (a /22)."
  type        = string
  default     = "10.100.16.0/22"
}

variable "spokes" {
  description = "Workload VPCs to create, by short name, with their address ranges (a /16 each)."
  type        = map(string)
  default = {
    app  = "10.101.0.0/16"
    data = "10.102.0.0/16"
  }
}

variable "endpoint_services" {
  description = "AWS services reached privately through the shared VPC, by their endpoint name."
  type        = list(string)
  default     = ["ssm", "ssmmessages", "ec2messages", "logs", "kms", "sts", "secretsmanager"]
}

variable "share_principals" {
  description = "Organisation, OU or account ARNs/IDs the transit gateway is shared with through RAM."
  type        = list(string)
  default     = []
}

variable "flow_log_retention_days" {
  description = "Days VPC and transit gateway flow logs are kept."
  type        = number
  default     = 90
}
