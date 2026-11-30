provider "google" {
  project = var.project_id
  region  = var.region
}

data "google_logging_project_cmek_settings" "central" {
  project    = var.project_id
  depends_on = [google_project_service.apis]
}

data "google_storage_project_service_account" "gcs" {
  project = var.project_id
}

locals {
  org          = "organizations/${var.org_id}"
  audit_filter = "logName:\"cloudaudit.googleapis.com\""
}

resource "google_project_service" "apis" {
  for_each           = toset(["logging.googleapis.com", "monitoring.googleapis.com", "cloudkms.googleapis.com", "pubsub.googleapis.com", "storage.googleapis.com", "bigquery.googleapis.com", "orgpolicy.googleapis.com"])
  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------- Encryption

resource "google_kms_key_ring" "logs" {
  name       = "${var.prefix}-central-logs"
  location   = var.log_location == "global" ? "global" : var.log_location
  depends_on = [google_project_service.apis]
}

resource "google_kms_crypto_key" "logs" {
  name            = "log-buckets"
  key_ring        = google_kms_key_ring.logs.id
  rotation_period = "7776000s"

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_kms_crypto_key_iam_member" "logging" {
  crypto_key_id = google_kms_crypto_key.logs.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:${data.google_logging_project_cmek_settings.central.service_account_id}"
}

resource "google_kms_key_ring" "archive" {
  name       = "${var.prefix}-log-archive"
  location   = var.region
  depends_on = [google_project_service.apis]
}

resource "google_kms_crypto_key" "archive" {
  name            = "log-archive"
  key_ring        = google_kms_key_ring.archive.id
  rotation_period = "7776000s"

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_kms_crypto_key_iam_member" "storage" {
  crypto_key_id = google_kms_crypto_key.archive.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:${data.google_storage_project_service_account.gcs.email_address}"
}

# ---------------------------------------------------------------- Log buckets

resource "google_logging_project_bucket_config" "audit" {
  project          = var.project_id
  location         = var.log_location
  bucket_id        = "${var.prefix}-audit"
  retention_days   = var.audit_retention_days
  enable_analytics = true
  description      = "Admin activity, data access, system event and policy audit logs from the whole organisation."

  cmek_settings {
    kms_key_name = google_kms_crypto_key.logs.id
  }
  depends_on = [google_kms_crypto_key_iam_member.logging]
}

resource "google_logging_project_bucket_config" "platform" {
  project          = var.project_id
  location         = var.log_location
  bucket_id        = "${var.prefix}-platform"
  retention_days   = var.platform_retention_days
  enable_analytics = true
  description      = "Everything else (application, VPC flow, load balancer logs) from the whole organisation."

  cmek_settings {
    kms_key_name = google_kms_crypto_key.logs.id
  }
  depends_on = [google_kms_crypto_key_iam_member.logging]
}

resource "google_logging_linked_dataset" "audit" {
  link_id     = replace("${var.prefix}_audit", "-", "_")
  bucket      = google_logging_project_bucket_config.audit.id
  description = "Query audit logs with BigQuery and Looker Studio."
}

resource "google_logging_log_view" "audit_readers" {
  name        = "auditors"
  bucket      = google_logging_project_bucket_config.audit.id
  description = "Admin activity and policy logs only (no data access logs), for auditors."
  filter      = "LOG_ID(\"cloudaudit.googleapis.com/activity\") OR LOG_ID(\"cloudaudit.googleapis.com/policy\")"
}

resource "google_logging_log_view_iam_member" "auditors" {
  count    = var.auditors_group == "" ? 0 : 1
  parent   = google_logging_project_bucket_config.audit.project
  location = google_logging_project_bucket_config.audit.location
  bucket   = google_logging_project_bucket_config.audit.bucket_id
  name     = google_logging_log_view.audit_readers.name
  role     = "roles/logging.viewAccessor"
  member   = "group:${var.auditors_group}"
}

# ---------------------------------------------------------------- Organisation sinks

resource "google_logging_organization_sink" "audit" {
  name             = "${var.prefix}-audit"
  org_id           = var.org_id
  destination      = "logging.googleapis.com/${google_logging_project_bucket_config.audit.id}"
  include_children = true
  filter           = local.audit_filter
}

resource "google_logging_organization_sink" "platform" {
  name             = "${var.prefix}-platform"
  org_id           = var.org_id
  destination      = "logging.googleapis.com/${google_logging_project_bucket_config.platform.id}"
  include_children = true
  filter           = "NOT ${local.audit_filter}"

  exclusions {
    name        = "noisy-debug"
    description = "Debug logs are not worth central storage."
    filter      = "severity < INFO"
  }
}

resource "google_logging_organization_sink" "siem" {
  name             = "${var.prefix}-siem"
  org_id           = var.org_id
  destination      = "pubsub.googleapis.com/${google_pubsub_topic.siem.id}"
  include_children = true
  filter           = "${local.audit_filter} AND severity >= NOTICE"
}

resource "google_logging_organization_sink" "archive" {
  name             = "${var.prefix}-archive"
  org_id           = var.org_id
  destination      = "storage.googleapis.com/${google_storage_bucket.archive.name}"
  include_children = true
  filter           = local.audit_filter
}

resource "google_project_iam_member" "audit_writer" {
  project = var.project_id
  role    = "roles/logging.bucketWriter"
  member  = google_logging_organization_sink.audit.writer_identity
}

resource "google_project_iam_member" "platform_writer" {
  project = var.project_id
  role    = "roles/logging.bucketWriter"
  member  = google_logging_organization_sink.platform.writer_identity
}

resource "google_pubsub_topic_iam_member" "siem_writer" {
  topic  = google_pubsub_topic.siem.id
  role   = "roles/pubsub.publisher"
  member = google_logging_organization_sink.siem.writer_identity
}

resource "google_storage_bucket_iam_member" "archive_writer" {
  bucket = google_storage_bucket.archive.name
  role   = "roles/storage.objectCreator"
  member = google_logging_organization_sink.archive.writer_identity
}

# ---------------------------------------------------------------- SIEM export and archive

resource "google_pubsub_topic" "siem" {
  name                       = "${var.prefix}-siem-export"
  message_retention_duration = "604800s"
  depends_on                 = [google_project_service.apis]
}

resource "google_pubsub_subscription" "siem" {
  name                       = "${var.prefix}-siem-pull"
  topic                      = google_pubsub_topic.siem.id
  ack_deadline_seconds       = 60
  message_retention_duration = "604800s"
  expiration_policy {
    ttl = ""
  }
}

resource "google_pubsub_subscription_iam_member" "siem_reader" {
  count        = var.siem_subscriber == "" ? 0 : 1
  subscription = google_pubsub_subscription.siem.id
  role         = "roles/pubsub.subscriber"
  member       = var.siem_subscriber
}

resource "google_storage_bucket" "archive" {
  name                        = var.archive_bucket_name
  location                    = var.region
  storage_class               = "ARCHIVE"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  retention_policy {
    retention_period = var.archive_retention_years * 365 * 24 * 3600
  }

  encryption {
    default_kms_key_name = google_kms_crypto_key.archive.id
  }

  lifecycle_rule {
    condition {
      age = var.archive_retention_years * 365 + 1
    }
    action {
      type = "Delete"
    }
  }
  depends_on = [google_kms_crypto_key_iam_member.storage]
}

# ---------------------------------------------------------------- What gets logged

# Admin reads everywhere, plus data reads and writes for the services that hold secrets and keys.
resource "google_organization_iam_audit_config" "all_services" {
  org_id  = var.org_id
  service = "allServices"

  audit_log_config {
    log_type = "ADMIN_READ"
  }
}

resource "google_organization_iam_audit_config" "secrets" {
  org_id  = var.org_id
  service = "secretmanager.googleapis.com"

  audit_log_config {
    log_type = "DATA_READ"
  }
  audit_log_config {
    log_type = "DATA_WRITE"
  }
}

resource "google_organization_iam_audit_config" "kms" {
  org_id  = var.org_id
  service = "cloudkms.googleapis.com"

  audit_log_config {
    log_type = "DATA_READ"
  }
  audit_log_config {
    log_type = "DATA_WRITE"
  }
}

resource "google_org_policy_policy" "no_audit_exemptions" {
  name   = "${local.org}/policies/iam.disableAuditLoggingExemption"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

resource "google_org_policy_policy" "detailed_audit" {
  name   = "${local.org}/policies/gcp.detailedAuditLoggingMode"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# ---------------------------------------------------------------- Monitoring scope and alerts

resource "google_monitoring_monitored_project" "scope" {
  for_each      = toset(var.monitored_projects)
  metrics_scope = "locations/global/metricsScopes/${var.project_id}"
  name          = each.value
}

resource "google_monitoring_notification_channel" "security" {
  display_name = "${var.prefix} security"
  type         = "email"
  labels       = { email_address = var.alert_email }
}

resource "google_logging_metric" "owner_changes" {
  name        = "${var.prefix}-owner-changes"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "Someone was granted or invited to the Owner role."
  filter      = "protoPayload.serviceName=\"cloudresourcemanager.googleapis.com\" AND (ProjectOwnership OR projectOwnerInvitee OR (protoPayload.serviceData.policyDelta.bindingDeltas.action=\"ADD\" AND protoPayload.serviceData.policyDelta.bindingDeltas.role=\"roles/owner\"))"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "owner_changes" {
  display_name = "${var.prefix}: Project ownership changed"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "Project ownership changed"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.owner_changes.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "Someone was granted or invited to the Owner role. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_logging_metric" "audit_config_changes" {
  name        = "${var.prefix}-audit-config-changes"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "Data access logging settings were changed."
  filter      = "protoPayload.methodName=\"SetIamPolicy\" AND protoPayload.serviceData.policyDelta.auditConfigDeltas:*"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "audit_config_changes" {
  display_name = "${var.prefix}: Audit configuration changed"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "Audit configuration changed"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.audit_config_changes.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "Data access logging settings were changed. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_logging_metric" "custom_role_changes" {
  name        = "${var.prefix}-custom-role-changes"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "A custom IAM role was created, changed or deleted."
  filter      = "resource.type=\"iam_role\" AND protoPayload.methodName=(\"google.iam.admin.v1.CreateRole\" OR \"google.iam.admin.v1.DeleteRole\" OR \"google.iam.admin.v1.UpdateRole\")"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "custom_role_changes" {
  display_name = "${var.prefix}: Custom role changed"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "Custom role changed"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.custom_role_changes.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "A custom IAM role was created, changed or deleted. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_logging_metric" "firewall_changes" {
  name        = "${var.prefix}-firewall-changes"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "A VPC firewall rule was created, changed or deleted."
  filter      = "resource.type=\"gce_firewall_rule\" AND protoPayload.methodName:(\"compute.firewalls.patch\" OR \"compute.firewalls.insert\" OR \"compute.firewalls.delete\")"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "firewall_changes" {
  display_name = "${var.prefix}: Firewall rule changed"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "Firewall rule changed"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.firewall_changes.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "A VPC firewall rule was created, changed or deleted. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_logging_metric" "sa_key_created" {
  name        = "${var.prefix}-sa-key-created"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "A downloadable service account key was created."
  filter      = "protoPayload.methodName=\"google.iam.admin.v1.CreateServiceAccountKey\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "sa_key_created" {
  display_name = "${var.prefix}: Service account key created"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "Service account key created"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.sa_key_created.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "A downloadable service account key was created. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_logging_metric" "sink_changes" {
  name        = "${var.prefix}-sink-changes"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "A log sink was changed or deleted, which may hide activity."
  filter      = "protoPayload.methodName:(\"ConfigServiceV2.UpdateSink\" OR \"ConfigServiceV2.DeleteSink\")"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "sink_changes" {
  display_name = "${var.prefix}: Log sink changed or deleted"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "Log sink changed or deleted"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.sink_changes.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "A log sink was changed or deleted, which may hide activity. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_logging_metric" "org_policy_changes" {
  name        = "${var.prefix}-org-policy-changes"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "An organisation policy was created, changed or deleted."
  filter      = "protoPayload.serviceName=\"orgpolicy.googleapis.com\" AND protoPayload.methodName:(\"CreatePolicy\" OR \"UpdatePolicy\" OR \"DeletePolicy\")"

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "org_policy_changes" {
  display_name = "${var.prefix}: Organisation policy changed"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "Organisation policy changed"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.org_policy_changes.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "An organisation policy was created, changed or deleted. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_logging_metric" "kms_key_destroyed" {
  name        = "${var.prefix}-kms-key-destroyed"
  bucket_name = google_logging_project_bucket_config.audit.id
  description = "An encryption key version was scheduled for destruction."
  filter      = "protoPayload.methodName=\"DestroyCryptoKeyVersion\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_alert_policy" "kms_key_destroyed" {
  display_name = "${var.prefix}: KMS key version destroyed"
  combiner     = "OR"
  severity     = "WARNING"

  conditions {
    display_name = "KMS key version destroyed"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.kms_key_destroyed.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "An encryption key version was scheduled for destruction. Open the audit log view and filter by this method to see who and where."
    mime_type = "text/markdown"
  }
}

resource "google_monitoring_dashboard" "security" {
  dashboard_json = jsonencode({
    displayName = "${var.prefix} security events"
    gridLayout = {
      columns = 2
      widgets = [for m in [
        google_logging_metric.owner_changes, google_logging_metric.sa_key_created, google_logging_metric.firewall_changes,
        google_logging_metric.org_policy_changes, google_logging_metric.sink_changes, google_logging_metric.kms_key_destroyed,
        ] : {
        title = m.description
        xyChart = { dataSets = [{ timeSeriesQuery = { timeSeriesFilter = {
          filter      = "metric.type=\"logging.googleapis.com/user/${m.name}\""
          aggregation = { alignmentPeriod = "3600s", perSeriesAligner = "ALIGN_SUM" }
        } } }] }
      }]
    }
  })
}
