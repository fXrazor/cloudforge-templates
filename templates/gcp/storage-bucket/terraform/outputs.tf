output "bucket_url" {
  description = "gs:// address of the bucket."
  value       = google_storage_bucket.main.url
}
