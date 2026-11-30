variable "prefix" {
  description = "Short word added to the start of every resource name."
  type        = string
  default     = "cloudforge"
}

variable "org_id" {
  description = "Numeric ID of the Google Cloud organisation the perimeter and policies apply to."
  type        = string
}

variable "project_id" {
  description = "ID of the security project that holds the log bucket and the restricted-access network."
  type        = string
}

variable "region" {
  description = "Region for the restricted-access subnet."
  type        = string
  default     = "europe-west2"
}

variable "access_policy_id" {
  description = "Numeric ID of the organisation's existing access policy. Leave blank to create one (an organisation can have only one)."
  type        = string
  default     = ""
}

variable "protected_project_numbers" {
  description = "Project numbers (not IDs) of the projects placed inside the perimeter."
  type        = list(string)
  default     = []
}

variable "restricted_services" {
  description = "APIs the perimeter protects."
  type        = list(string)
  default = [
    "storage.googleapis.com", "bigquery.googleapis.com", "secretmanager.googleapis.com", "cloudkms.googleapis.com",
    "pubsub.googleapis.com", "sqladmin.googleapis.com", "spanner.googleapis.com", "aiplatform.googleapis.com",
  ]
}

variable "corporate_ip_ranges" {
  description = "Public IP ranges of your offices or VPN, allowed to reach protected APIs from outside the perimeter."
  type        = list(string)
  default     = []
}

variable "admin_members" {
  description = "Identities always allowed in, such as group:platform-admins@example.com."
  type        = list(string)
  default     = []
}

variable "enforce_perimeter" {
  description = "Enforce the perimeter. Off keeps it in dry-run, which only logs what would be blocked."
  type        = bool
  default     = false
}

variable "allowed_locations" {
  description = "Locations resources may be created in, as org policy value groups or regions."
  type        = list(string)
  default     = ["in:europe-locations"]
}

variable "allowed_customer_ids" {
  description = "Cloud Identity customer IDs allowed in IAM policies (domain restricted sharing). Leave empty to skip."
  type        = list(string)
  default     = []
}

variable "subnet_cidr" {
  description = "Address range of the restricted-access subnet."
  type        = string
  default     = "10.120.0.0/24"
}

variable "security_team_group" {
  description = "Email of the Google group that triages perimeter violations. Leave blank to skip."
  type        = string
  default     = ""
}

variable "security_email" {
  description = "Email for security notifications and perimeter violation alerts."
  type        = string
}

variable "log_retention_days" {
  description = "Days audit logs are kept in the security log bucket."
  type        = number
  default     = 400
}
