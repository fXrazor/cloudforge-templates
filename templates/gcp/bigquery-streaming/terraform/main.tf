data "google_project" "current" {}

locals {
  pubsub_agent = "serviceAccount:service-${data.google_project.current.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
  dataset_id   = replace("${var.prefix}_events", "-", "_")
}

resource "google_project_service" "apis" {
  for_each           = toset(["bigquery.googleapis.com", "pubsub.googleapis.com", "monitoring.googleapis.com"])
  service            = each.key
  disable_on_destroy = false
}

resource "google_bigquery_dataset" "events" {
  dataset_id                 = local.dataset_id
  location                   = var.dataset_location
  description                = "Events streamed from Pub/Sub"
  delete_contents_on_destroy = false
  depends_on                 = [google_project_service.apis]
}

resource "google_bigquery_table" "events" {
  dataset_id               = google_bigquery_dataset.events.dataset_id
  table_id                 = "events"
  deletion_protection      = true
  require_partition_filter = true

  time_partitioning {
    type          = "DAY"
    field         = "publish_time"
    expiration_ms = var.partition_expiration_days * 86400000
  }

  clustering = ["attributes"]

  # Columns a BigQuery subscription writes when write_metadata is on.
  schema = jsonencode([
    { name = "subscription_name", type = "STRING", mode = "NULLABLE" },
    { name = "message_id", type = "STRING", mode = "NULLABLE" },
    { name = "publish_time", type = "TIMESTAMP", mode = "NULLABLE" },
    { name = "data", type = "STRING", mode = "NULLABLE" },
    { name = "attributes", type = "STRING", mode = "NULLABLE" },
  ])
}

resource "google_pubsub_topic" "events" {
  name                       = "${var.prefix}-events"
  message_retention_duration = "86400s"
  depends_on                 = [google_project_service.apis]
}

resource "google_pubsub_topic" "dead_letter" {
  name = "${var.prefix}-events-dead-letter"
}

resource "google_pubsub_subscription" "dead_letter" {
  name                       = "${var.prefix}-dead-letter-review"
  topic                      = google_pubsub_topic.dead_letter.id
  message_retention_duration = "604800s"
}

# The Pub/Sub service agent writes rows, so it needs edit rights on the table's dataset.
resource "google_bigquery_dataset_iam_member" "agent_writer" {
  dataset_id = google_bigquery_dataset.events.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = local.pubsub_agent
}

resource "google_project_iam_member" "agent_metadata" {
  project = var.project_id
  role    = "roles/bigquery.metadataViewer"
  member  = local.pubsub_agent
}

resource "google_pubsub_subscription" "to_bigquery" {
  name  = "${var.prefix}-to-bigquery"
  topic = google_pubsub_topic.events.id

  bigquery_config {
    table               = "${var.project_id}.${google_bigquery_dataset.events.dataset_id}.${google_bigquery_table.events.table_id}"
    write_metadata      = true
    drop_unknown_fields = true
  }

  dead_letter_policy {
    dead_letter_topic     = google_pubsub_topic.dead_letter.id
    max_delivery_attempts = 5
  }

  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "600s"
  }

  depends_on = [google_bigquery_dataset_iam_member.agent_writer, google_project_iam_member.agent_metadata]
}

resource "google_pubsub_topic_iam_member" "agent_dead_letter" {
  topic  = google_pubsub_topic.dead_letter.id
  role   = "roles/pubsub.publisher"
  member = local.pubsub_agent
}

resource "google_pubsub_subscription_iam_member" "agent_ack" {
  subscription = google_pubsub_subscription.to_bigquery.id
  role         = "roles/pubsub.subscriber"
  member       = local.pubsub_agent
}

resource "google_service_account" "publisher" {
  account_id   = "${var.prefix}-publisher"
  display_name = "Event publisher for ${var.prefix}"
}

resource "google_pubsub_topic_iam_member" "publisher" {
  topic  = google_pubsub_topic.events.id
  role   = "roles/pubsub.publisher"
  member = google_service_account.publisher.member
}

resource "google_bigquery_dataset_iam_member" "analyst" {
  count      = var.analyst_member == "" ? 0 : 1
  dataset_id = google_bigquery_dataset.events.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = var.analyst_member
}

resource "google_monitoring_alert_policy" "dead_letters" {
  display_name          = "${var.prefix} events reaching the dead-letter topic"
  combiner              = "OR"
  notification_channels = var.notification_channels

  conditions {
    display_name = "Undelivered dead-letter messages"
    condition_threshold {
      filter          = "resource.type = \"pubsub_subscription\" AND resource.labels.subscription_id = \"${google_pubsub_subscription.dead_letter.name}\" AND metric.type = \"pubsub.googleapis.com/subscription/num_undelivered_messages\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "300s"
      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_MAX"
      }
    }
  }
}
