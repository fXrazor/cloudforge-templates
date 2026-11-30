variable "kubeconfig" {
  type        = string
  description = "Path to the kubeconfig file Terraform uses to reach the cluster."
  default     = "~/.kube/config"
}

variable "namespace" {
  type        = string
  description = "Namespace this template creates for the database."
  default     = "database"
}

variable "credentials_secret" {
  type        = string
  description = "Name of a Secret you create in the namespace with POSTGRES_USER and POSTGRES_PASSWORD keys."
  default     = "postgres-credentials"
}

variable "storage_class" {
  type        = string
  description = "Storage class for the data volume. Empty uses the cluster default."
  default     = ""
}

variable "storage_size" {
  type        = string
  description = "Size of the data volume."
  default     = "20Gi"
}

variable "image" {
  type        = string
  description = "PostgreSQL image, pinned to a version."
  default     = "postgres:17.2"
}

variable "client_namespaces" {
  type        = list(string)
  description = "Namespaces whose pods may connect to the database."
  default     = ["default"]
}
