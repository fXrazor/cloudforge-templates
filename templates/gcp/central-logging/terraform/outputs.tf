output "audit_bucket" {
  description = "Log bucket holding organisation audit logs."
  value       = google_logging_project_bucket_config.audit.id
}

output "audit_dataset" {
  description = "BigQuery dataset linked to the audit bucket, for SQL queries."
  value       = google_logging_linked_dataset.audit.bigquery_dataset[0].dataset_id
}

output "siem_subscription" {
  description = "Pub/Sub subscription your SIEM pulls from."
  value       = google_pubsub_subscription.siem.id
}

output "archive_bucket" {
  description = "Locked archive bucket for long-term audit evidence."
  value       = google_storage_bucket.archive.name
}
