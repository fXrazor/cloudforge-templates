output "access_policy" {
  description = "Access policy that holds the perimeter and access levels."
  value       = local.policy
}

output "perimeter_name" {
  description = "Full name of the service perimeter."
  value       = google_access_context_manager_service_perimeter.main.name
}

output "restricted_network" {
  description = "Network whose workloads reach Google APIs only through the restricted VIP."
  value       = google_compute_network.restricted.id
}

output "security_log_bucket" {
  description = "Log bucket that receives organisation audit and perimeter logs."
  value       = google_logging_project_bucket_config.security.id
}
