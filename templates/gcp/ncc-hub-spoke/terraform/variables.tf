variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "project_id" {
  description = "ID of the network host project the hub and VPCs are created in."
  type        = string
}

variable "region" {
  description = "Region for the subnets, NAT and test VMs."
  type        = string
  default     = "europe-west2"
}

variable "shared_cidr" {
  description = "Subnet range of the shared services VPC at the centre of the star."
  type        = string
  default     = "10.130.0.0/22"
}

variable "workloads" {
  description = "Workload VPCs at the edge of the star, by short name, with their subnet ranges."
  type        = map(string)
  default = {
    prod    = "10.131.0.0/20"
    nonprod = "10.132.0.0/20"
  }
}

variable "internal_domain" {
  description = "Private DNS domain (ending with a dot) the shared VPC hosts and every workload VPC can resolve."
  type        = string
  default     = "internal.example.com."
}

variable "psc_address" {
  description = "Internal IP address for the Private Service Connect endpoint to Google APIs. It must sit outside every subnet range."
  type        = string
  default     = "10.130.255.10"
}

variable "network_admins_group" {
  description = "Email of the Google group that administers the network. Leave blank to skip."
  type        = string
  default     = ""
}

variable "security_admins_group" {
  description = "Email of the Google group that manages firewall policy. Leave blank to skip."
  type        = string
  default     = ""
}

variable "alert_email" {
  description = "Email told when denied connections spike. Leave blank to create the alert without notification."
  type        = string
  default     = ""
}

variable "create_test_vms" {
  description = "Create one small VM per workload VPC for connectivity tests (reach them with IAP)."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Days firewall and DNS logs are kept in the network log bucket."
  type        = number
  default     = 30
}
