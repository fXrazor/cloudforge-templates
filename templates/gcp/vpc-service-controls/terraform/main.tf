provider "google" {
  project = var.project_id
  region  = var.region
}

locals {
  org            = "organizations/${var.org_id}"
  policy_id      = var.access_policy_id != "" ? var.access_policy_id : google_access_context_manager_access_policy.org[0].name
  policy         = "accessPolicies/${local.policy_id}"
  resources      = [for n in var.protected_project_numbers : "projects/${n}"]
  access_levels  = concat(length(var.corporate_ip_ranges) > 0 ? [google_access_context_manager_access_level.corporate_network.name] : [], [google_access_context_manager_access_level.admins.name])
  restricted_vip = ["199.36.153.4", "199.36.153.5", "199.36.153.6", "199.36.153.7"]
}

resource "google_project_service" "apis" {
  for_each           = toset(["accesscontextmanager.googleapis.com", "logging.googleapis.com", "monitoring.googleapis.com", "orgpolicy.googleapis.com", "dns.googleapis.com", "compute.googleapis.com", "essentialcontacts.googleapis.com", "cloudkms.googleapis.com", "cloudresourcemanager.googleapis.com"])
  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------- Access policy and levels

resource "google_access_context_manager_access_policy" "org" {
  count      = var.access_policy_id == "" ? 1 : 0
  parent     = local.org
  title      = "${var.prefix} organisation policy"
  depends_on = [google_project_service.apis]
}

resource "google_access_context_manager_access_level" "corporate_network" {
  parent      = local.policy
  name        = "${local.policy}/accessLevels/${replace(var.prefix, "-", "_")}_corporate_network"
  title       = "Corporate network"
  description = "Requests from your offices or VPN."

  basic {
    conditions {
      ip_subnetworks = length(var.corporate_ip_ranges) > 0 ? var.corporate_ip_ranges : ["192.0.2.0/32"]
    }
  }
}

resource "google_access_context_manager_access_level" "admins" {
  parent      = local.policy
  name        = "${local.policy}/accessLevels/${replace(var.prefix, "-", "_")}_admins"
  title       = "Platform administrators"
  description = "Break-glass identities that may always reach protected APIs."

  basic {
    conditions {
      members = length(var.admin_members) > 0 ? var.admin_members : ["serviceAccount:${google_service_account.perimeter_admin.email}"]
    }
  }
}

resource "google_service_account" "perimeter_admin" {
  account_id   = "${var.prefix}-perimeter-admin"
  display_name = "Perimeter break-glass identity"
  description  = "Allowed through the perimeter. Grant impersonation only to the platform team."
}

# ---------------------------------------------------------------- Service perimeter

resource "google_access_context_manager_service_perimeter" "main" {
  parent                    = local.policy
  name                      = "${local.policy}/servicePerimeters/${replace(var.prefix, "-", "_")}_main"
  title                     = "${var.prefix} main perimeter"
  description               = "Data in these projects can only be reached from inside the perimeter or an approved access level."
  perimeter_type            = "PERIMETER_TYPE_REGULAR"
  use_explicit_dry_run_spec = !var.enforce_perimeter

  # Enforced configuration (empty until you turn enforcement on).
  dynamic "status" {
    for_each = var.enforce_perimeter ? [1] : []
    content {
      resources           = local.resources
      restricted_services = var.restricted_services
      access_levels       = local.access_levels

      vpc_accessible_services {
        enable_restriction = true
        allowed_services   = ["RESTRICTED-SERVICES"]
      }
    }
  }

  # Dry run: violations are logged but not blocked.
  dynamic "spec" {
    for_each = var.enforce_perimeter ? [] : [1]
    content {
      resources           = local.resources
      restricted_services = var.restricted_services
      access_levels       = local.access_levels

      vpc_accessible_services {
        enable_restriction = true
        allowed_services   = ["RESTRICTED-SERVICES"]
      }

      egress_policies {
        title = "Read Google-managed public datasets"
        egress_from {
          identity_type = "ANY_IDENTITY"
        }
        egress_to {
          resources = ["projects/1057666841514"]
          operations {
            service_name = "bigquery.googleapis.com"
            method_selectors {
              method = "*"
            }
          }
        }
      }
    }
  }
}

# ---------------------------------------------------------------- Organisation policies

# Every VM signs in with OS Login (IAM), not project SSH keys.
resource "google_org_policy_policy" "require_os_login" {
  name   = "${local.org}/policies/compute.requireOsLogin"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# No interactive serial console access.
resource "google_org_policy_policy" "no_serial_port" {
  name   = "${local.org}/policies/compute.disableSerialPortAccess"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# New projects start without the wide-open default network.
resource "google_org_policy_policy" "skip_default_network" {
  name   = "${local.org}/policies/compute.skipDefaultNetworkCreation"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# No downloadable service account keys; use workload identity or impersonation.
resource "google_org_policy_policy" "no_service_account_keys" {
  name   = "${local.org}/policies/iam.disableServiceAccountKeyCreation"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# Buckets use IAM only, no object ACLs.
resource "google_org_policy_policy" "uniform_bucket_access" {
  name   = "${local.org}/policies/storage.uniformBucketLevelAccess"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# Buckets can never be made public.
resource "google_org_policy_policy" "no_public_buckets" {
  name   = "${local.org}/policies/storage.publicAccessPrevention"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# Cloud SQL instances have no public IP.
resource "google_org_policy_policy" "no_public_sql" {
  name   = "${local.org}/policies/sql.restrictPublicIp"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# Only Shielded VMs with Secure Boot.
resource "google_org_policy_policy" "shielded_vms" {
  name   = "${local.org}/policies/compute.requireShieldedVm"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

# Default service accounts do not get the Editor role.
resource "google_org_policy_policy" "no_default_sa_editor" {
  name   = "${local.org}/policies/iam.automaticIamGrantsForDefaultServiceAccounts"
  parent = local.org

  spec {
    rules {
      enforce = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

resource "google_org_policy_policy" "resource_locations" {
  name   = "${local.org}/policies/gcp.resourceLocations"
  parent = local.org

  spec {
    rules {
      values {
        allowed_values = var.allowed_locations
      }
    }
  }
}

resource "google_org_policy_policy" "vm_external_ip" {
  name   = "${local.org}/policies/compute.vmExternalIpAccess"
  parent = local.org

  spec {
    rules {
      deny_all = "TRUE"
    }
  }
}

resource "google_org_policy_policy" "restrict_vpc_peering" {
  name   = "${local.org}/policies/compute.restrictVpcPeering"
  parent = local.org

  spec {
    rules {
      values {
        allowed_values = ["under:${local.org}"]
      }
    }
  }
}

resource "google_org_policy_policy" "allowed_domains" {
  count  = length(var.allowed_customer_ids) > 0 ? 1 : 0
  name   = "${local.org}/policies/iam.allowedPolicyMemberDomains"
  parent = local.org

  spec {
    rules {
      values {
        allowed_values = var.allowed_customer_ids
      }
    }
  }
}

resource "google_folder" "restricted" {
  display_name = "${var.prefix}-restricted-workloads"
  parent       = local.org
}

# Inside the restricted folder, data services must use customer-managed keys.
resource "google_org_policy_policy" "folder_require_cmek" {
  name   = "${google_folder.restricted.name}/policies/gcp.restrictNonCmekServices"
  parent = google_folder.restricted.name

  spec {
    rules {
      values {
        denied_values = ["storage.googleapis.com", "bigquery.googleapis.com", "pubsub.googleapis.com", "sqladmin.googleapis.com"]
      }
    }
  }
}

resource "google_organization_iam_member" "security_team_policy_reader" {
  count  = var.security_team_group == "" ? 0 : 1
  org_id = var.org_id
  role   = "roles/accesscontextmanager.policyReader"
  member = "group:${var.security_team_group}"
}

# ---------------------------------------------------------------- Restricted-access network

resource "google_compute_network" "restricted" {
  name                    = "${var.prefix}-restricted"
  auto_create_subnetworks = false
  routing_mode            = "GLOBAL"
  depends_on              = [google_project_service.apis]
}

resource "google_compute_subnetwork" "restricted" {
  name                     = "${var.prefix}-restricted-${var.region}"
  network                  = google_compute_network.restricted.id
  region                   = var.region
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# Google APIs are reached only through the restricted VIP, which enforces the perimeter.
resource "google_compute_route" "restricted_vip" {
  name             = "${var.prefix}-restricted-googleapis"
  network          = google_compute_network.restricted.name
  dest_range       = "199.36.153.4/30"
  next_hop_gateway = "default-internet-gateway"
  priority         = 100
}

resource "google_compute_firewall" "allow_restricted_vip" {
  name               = "${var.prefix}-allow-restricted-googleapis"
  network            = google_compute_network.restricted.name
  direction          = "EGRESS"
  priority           = 100
  destination_ranges = ["199.36.153.4/30"]

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "deny_egress" {
  name               = "${var.prefix}-deny-all-egress"
  network            = google_compute_network.restricted.name
  direction          = "EGRESS"
  priority           = 65000
  destination_ranges = ["0.0.0.0/0"]

  deny {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_dns_managed_zone" "googleapis" {
  name        = "${var.prefix}-googleapis"
  dns_name    = "googleapis.com."
  description = "Sends every Google API name to the restricted VIP."
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = google_compute_network.restricted.id
    }
  }
}

resource "google_dns_record_set" "restricted" {
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "restricted.googleapis.com."
  type         = "A"
  ttl          = 300
  rrdatas      = local.restricted_vip
}

resource "google_dns_record_set" "wildcard" {
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "*.googleapis.com."
  type         = "CNAME"
  ttl          = 300
  rrdatas      = ["restricted.googleapis.com."]
}

# ---------------------------------------------------------------- Security logs

data "google_logging_project_cmek_settings" "security" {
  project    = var.project_id
  depends_on = [google_project_service.apis]
}

resource "google_kms_key_ring" "logs" {
  name       = "${var.prefix}-security-logs"
  location   = "global"
  depends_on = [google_project_service.apis]
}

resource "google_kms_crypto_key" "logs" {
  name            = "security-logs"
  key_ring        = google_kms_key_ring.logs.id
  rotation_period = "7776000s"

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_kms_crypto_key_iam_member" "logging" {
  crypto_key_id = google_kms_crypto_key.logs.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:${data.google_logging_project_cmek_settings.security.service_account_id}"
}

resource "google_logging_project_bucket_config" "security" {
  project          = var.project_id
  location         = "global"
  bucket_id        = "${var.prefix}-security"
  retention_days   = var.log_retention_days
  enable_analytics = true
  description      = "Organisation audit and perimeter logs."

  cmek_settings {
    kms_key_name = google_kms_crypto_key.logs.id
  }
  depends_on = [google_kms_crypto_key_iam_member.logging]
}

resource "google_logging_linked_dataset" "security" {
  link_id     = replace("${var.prefix}_security", "-", "_")
  bucket      = google_logging_project_bucket_config.security.id
  description = "Query security logs from BigQuery."
}

resource "google_logging_organization_sink" "security" {
  name             = "${var.prefix}-security"
  org_id           = var.org_id
  destination      = "logging.googleapis.com/${google_logging_project_bucket_config.security.id}"
  include_children = true
  filter           = "logName:\"cloudaudit.googleapis.com\" OR protoPayload.metadata.@type=\"type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata\""
}

resource "google_project_iam_member" "sink_writer" {
  project = var.project_id
  role    = "roles/logging.bucketWriter"
  member  = google_logging_organization_sink.security.writer_identity
}

resource "google_logging_log_view" "perimeter" {
  name        = "perimeter-violations"
  bucket      = google_logging_project_bucket_config.security.id
  description = "Only VPC Service Controls entries, for people who triage perimeter blocks."
  filter      = "SOURCE(\"${local.org}\") AND protoPayload.metadata.@type=\"type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata\""
}

resource "google_logging_log_view_iam_member" "security_team" {
  count    = var.security_team_group == "" ? 0 : 1
  parent   = google_logging_project_bucket_config.security.project
  location = google_logging_project_bucket_config.security.location
  bucket   = google_logging_project_bucket_config.security.bucket_id
  name     = google_logging_log_view.perimeter.name
  role     = "roles/logging.viewAccessor"
  member   = "group:${var.security_team_group}"
}

resource "google_logging_metric" "perimeter_violations" {
  name        = "${var.prefix}-perimeter-violations"
  bucket_name = google_logging_project_bucket_config.security.id
  description = "Requests the perimeter blocked, or would block in dry-run."
  filter      = "protoPayload.metadata.@type=\"type.googleapis.com/google.cloud.audit.VpcServiceControlAuditMetadata\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_notification_channel" "security" {
  display_name = "${var.prefix} security"
  type         = "email"
  labels       = { email_address = var.security_email }
}

resource "google_monitoring_alert_policy" "perimeter_violations" {
  display_name = "${var.prefix} perimeter violations"
  combiner     = "OR"

  conditions {
    display_name = "Blocked requests"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.perimeter_violations.name}\" AND resource.type=\"global\""
      comparison      = "COMPARISON_GT"
      threshold_value = 10
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.security.id]

  documentation {
    content   = "VPC Service Controls blocked (or in dry-run would block) more than 10 requests in 5 minutes. Open the perimeter-violations log view to see which identity and API."
    mime_type = "text/markdown"
  }
}

resource "google_essential_contacts_contact" "security" {
  parent                              = local.org
  email                               = var.security_email
  language_tag                        = "en-GB"
  notification_category_subscriptions = ["SECURITY", "TECHNICAL"]
  depends_on                          = [google_project_service.apis]
}
