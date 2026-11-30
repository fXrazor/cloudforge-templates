variable "kubeconfig" {
  type        = string
  description = "Path to the kubeconfig file Terraform uses to reach the cluster."
  default     = "~/.kube/config"
}

variable "namespace" {
  type        = string
  description = "Namespace this template creates for the application."
  default     = "web"
}

variable "app_name" {
  type        = string
  description = "Name of the application."
  default     = "web"
}

variable "blue_image" {
  type        = string
  description = "Image of the blue release."
  default     = "nginxinc/nginx-unprivileged:1.27"
}

variable "green_image" {
  type        = string
  description = "Image of the green release."
  default     = "nginxinc/nginx-unprivileged:1.27"
}

variable "live_colour" {
  type        = string
  description = "Which release receives live traffic: blue or green."
  default     = "blue"
  validation {
    condition     = contains(["blue", "green"], var.live_colour)
    error_message = "Choose blue or green."
  }
}

variable "hostname" {
  type        = string
  description = "DNS name users browse to."
}

variable "ingress_class" {
  type        = string
  description = "Ingress controller that serves the app."
  default     = "nginx"
}

variable "tls_secret_name" {
  type        = string
  description = "Existing TLS secret in the namespace for HTTPS. Empty serves plain HTTP."
  default     = ""
}

variable "replicas" {
  type        = number
  description = "Minimum replicas of each release."
  default     = 2
}
