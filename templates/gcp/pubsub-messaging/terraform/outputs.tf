output "topic" {
  description = "Publishers send messages here."
  value       = google_pubsub_topic.events.id
}

output "worker_service_account" {
  description = "Run your worker as this identity to pull from the subscription."
  value       = google_service_account.worker.email
}
