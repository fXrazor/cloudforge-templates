variable "prefix" {
  description = "Short word used for the top management group and resource names."
  type        = string
  default     = "cloudforge"
}

variable "location" {
  description = "Azure region for the management resources and policy identities."
  type        = string
  default     = "uksouth"
}

variable "allowed_locations" {
  description = "Azure regions resources may be created in anywhere under the hierarchy."
  type        = list(string)
  default     = ["uksouth", "ukwest"]
}

variable "corp_subscriptions" {
  description = "Subscriptions to place under Corp (internal, private workloads), by short name with their subscription IDs."
  type        = map(string)
  default     = {}
}

variable "online_subscriptions" {
  description = "Subscriptions to place under Online (internet-facing workloads), by short name with their subscription IDs."
  type        = map(string)
  default     = {}
}

variable "sandbox_subscriptions" {
  description = "Subscriptions to place under Sandbox (experiments, no connectivity), by short name with their subscription IDs."
  type        = map(string)
  default     = {}
}

variable "place_current_subscription" {
  description = "Move the subscription Terraform runs in under the Management group."
  type        = bool
  default     = false
}

variable "platform_admins_group_id" {
  description = "Object ID of the Entra group that owns the whole hierarchy. Leave blank to skip."
  type        = string
  default     = ""
}

variable "security_readers_group_id" {
  description = "Object ID of the Entra group that may read everything for security reviews. Leave blank to skip."
  type        = string
  default     = ""
}

variable "monthly_budget" {
  description = "Monthly spend, in your billing currency, for all landing zones together before an alert is sent."
  type        = number
  default     = 1000
}

variable "subscription_budget" {
  description = "Monthly spend for each placed subscription before its owners are alerted."
  type        = number
  default     = 200
}

variable "budget_emails" {
  description = "Emails told when a budget reaches 80% and 100%."
  type        = list(string)
  default     = []
}

variable "required_tag" {
  description = "Tag every resource group must carry, such as costCentre."
  type        = string
  default     = "costCentre"
}

variable "enforce_policy" {
  description = "Deny non-compliant changes instead of only reporting them."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Days activity logs stay in the workspace before only the archive keeps them."
  type        = number
  default     = 90
}
