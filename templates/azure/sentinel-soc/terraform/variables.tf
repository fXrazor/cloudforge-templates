variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "location" {
  description = "Azure region for the SOC workspace."
  type        = string
  default     = "uksouth"
}

variable "retention_days" {
  description = "Days security data is kept in the workspace (Sentinel includes 90 days at no extra retention charge)."
  type        = number
  default     = 90
}

variable "daily_quota_gb" {
  description = "Daily ingestion cap in GB. -1 means no cap."
  type        = number
  default     = -1
}

variable "enable_entra_connector" {
  description = "Connect Microsoft Entra ID sign-in and audit logs (needs Entra ID P1 or P2 and Security Administrator)."
  type        = bool
  default     = false
}

variable "defender_plans" {
  description = "Microsoft Defender for Cloud plans to turn on for the subscription, such as VirtualMachines, StorageAccounts, KeyVaults or Arm."
  type        = list(string)
  default     = []
}

variable "security_contact_email" {
  description = "Email Defender for Cloud and the SOC alerts notify. Leave blank to notify nobody."
  type        = string
  default     = ""
}

variable "trusted_ip_ranges" {
  description = "Office or VPN ranges the sign-in rules treat as trusted."
  type        = list(string)
  default     = []
}

variable "vip_accounts" {
  description = "User principal names of high-value accounts whose activity raises severity."
  type        = list(string)
  default     = []
}

variable "deploy_agent_policy" {
  description = "Assign the built-in policies that install Azure Monitor Agent on Windows and Linux machines and send their security events here."
  type        = bool
  default     = true
}
