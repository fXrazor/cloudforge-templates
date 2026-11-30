variable "kubeconfig" {
  type        = string
  description = "Path to the kubeconfig file Terraform uses to reach the cluster."
  default     = "~/.kube/config"
}

variable "namespace" {
  type        = string
  description = "Existing namespace the job runs in."
  default     = "default"
}

variable "name" {
  type        = string
  description = "Name of the job."
  default     = "nightly-report"
}

variable "schedule" {
  type        = string
  description = "When the job runs, in cron format (minute hour day month weekday), UTC unless time_zone is set."
  default     = "0 2 * * *"
}

variable "time_zone" {
  type        = string
  description = "IANA time zone for the schedule."
  default     = "Etc/UTC"
}

variable "image" {
  type        = string
  description = "Container image the job runs."
  default     = "busybox:1.36"
}
