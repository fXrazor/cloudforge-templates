variable "prefix" {
  type        = string
  description = "Short word added to the start of every resource name."
  default     = "cloudforge"
}

variable "region" {
  type        = string
  description = "AWS Region every resource is created in."
  default     = "eu-west-2"
}

variable "repository_name" {
  type        = string
  description = "Name of the image repository."
  default     = "app"
}

variable "keep_images" {
  type        = number
  description = "How many tagged images to keep. Older ones are deleted automatically."
  default     = 30
}

variable "pull_account_ids" {
  type        = list(string)
  description = "Other AWS account IDs allowed to pull images. Empty means only this account."
  default     = []
}
