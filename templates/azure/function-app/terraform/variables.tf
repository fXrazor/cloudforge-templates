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

variable "storage_account_name" {
  type        = string
  description = "Globally unique name of the storage account that holds the function code and state."
  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "Use 3-24 lowercase letters and digits."
  }
}

variable "runtime" {
  type        = string
  description = "Language runtime of the function app."
  default     = "python"
  validation {
    condition     = contains(["python", "node", "dotnet-isolated", "java", "powershell"], var.runtime)
    error_message = "Choose python, node, dotnet-isolated, java or powershell."
  }
}

variable "runtime_version" {
  type        = string
  description = "Version of the language runtime."
  default     = "3.12"
}
