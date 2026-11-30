output "service_url" {
  description = "Address of the Cloud Run service."
  value       = google_cloud_run_v2_service.app.uri
}

output "image_repository" {
  description = "Push your image here, then set image to it."
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}"
}
