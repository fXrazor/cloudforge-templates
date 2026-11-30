output "topic" {
  description = "Publish JSON events here."
  value       = google_pubsub_topic.events.id
}

output "table" {
  description = "Query events with SELECT ... FROM this table WHERE publish_time > ..."
  value       = "${var.project_id}.${google_bigquery_dataset.events.dataset_id}.${google_bigquery_table.events.table_id}"
}

output "publisher_service_account" {
  description = "Run producers as this identity."
  value       = google_service_account.publisher.email
}
