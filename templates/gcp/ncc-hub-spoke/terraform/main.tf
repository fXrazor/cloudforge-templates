provider "google" {
  project = var.project_id
  region  = var.region
}

data "google_project" "current" {}

locals {
  networks = merge({ shared = var.shared_cidr }, var.workloads)
  hub_path = "projects/${var.project_id}/locations/global/hubs/${google_network_connectivity_hub.main.name}"
  iap      = "35.235.240.0/20"
  health   = ["35.191.0.0/16", "130.211.0.0/22"]
}

resource "google_project_service" "apis" {
  for_each           = toset(["compute.googleapis.com", "networkconnectivity.googleapis.com", "dns.googleapis.com", "logging.googleapis.com", "monitoring.googleapis.com", "iap.googleapis.com", "orgpolicy.googleapis.com"])
  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------- Networks

resource "google_compute_network" "vpc" {
  for_each                        = local.networks
  name                            = "${var.prefix}-${each.key}"
  auto_create_subnetworks         = false
  routing_mode                    = "GLOBAL"
  delete_default_routes_on_create = false
  depends_on                      = [google_project_service.apis]
}

resource "google_compute_subnetwork" "main" {
  for_each                 = local.networks
  name                     = "${var.prefix}-${each.key}-${var.region}"
  network                  = google_compute_network.vpc[each.key].id
  region                   = var.region
  ip_cidr_range            = each.value
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_router" "nat" {
  for_each = local.networks
  name     = "${var.prefix}-${each.key}-router"
  network  = google_compute_network.vpc[each.key].id
  region   = var.region
}

resource "google_compute_router_nat" "main" {
  for_each                           = local.networks
  name                               = "${var.prefix}-${each.key}-nat"
  router                             = google_compute_router.nat[each.key].name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

resource "google_dns_policy" "logging" {
  name           = "${var.prefix}-dns-logging"
  enable_logging = true

  dynamic "networks" {
    for_each = google_compute_network.vpc
    content {
      network_url = networks.value.id
    }
  }
}

# ---------------------------------------------------------------- Network Connectivity Center (star)

resource "google_network_connectivity_hub" "main" {
  name            = "${var.prefix}-hub"
  description     = "Shared services at the centre; workloads at the edge reach the centre but not each other."
  preset_topology = "STAR"
  export_psc      = true
  depends_on      = [google_project_service.apis]
}

resource "google_network_connectivity_spoke" "shared" {
  name     = "${var.prefix}-shared"
  location = "global"
  hub      = google_network_connectivity_hub.main.id
  group    = "${local.hub_path}/groups/center"

  linked_vpc_network {
    uri = google_compute_network.vpc["shared"].self_link
  }
}

resource "google_network_connectivity_spoke" "workload" {
  for_each = var.workloads
  name     = "${var.prefix}-${each.key}"
  location = "global"
  hub      = google_network_connectivity_hub.main.id
  group    = "${local.hub_path}/groups/edge"

  linked_vpc_network {
    uri = google_compute_network.vpc[each.key].self_link
  }
  depends_on = [google_network_connectivity_spoke.shared]
}

# ---------------------------------------------------------------- Secure tags for firewall targeting

# Firewall tags are bound to one VPC, so each workload VPC gets its own tier key.
resource "google_tags_tag_key" "tier" {
  for_each    = var.workloads
  parent      = "projects/${var.project_id}"
  short_name  = "${var.prefix}-${each.key}-tier"
  description = "Application tier in the ${each.key} VPC, used by the network firewall policy."
  purpose     = "GCE_FIREWALL"
  purpose_data = {
    network = "${var.project_id}/${google_compute_network.vpc[each.key].name}"
  }
}

resource "google_tags_tag_value" "web" {
  for_each    = var.workloads
  parent      = google_tags_tag_key.tier[each.key].id
  short_name  = "web"
  description = "Front-end VMs in ${each.key}."
}

resource "google_tags_tag_value" "db" {
  for_each    = var.workloads
  parent      = google_tags_tag_key.tier[each.key].id
  short_name  = "db"
  description = "Database VMs in ${each.key}."
}

# ---------------------------------------------------------------- Network firewall policy

resource "google_compute_network_firewall_policy" "main" {
  name        = "${var.prefix}-network-policy"
  description = "One firewall policy shared by every VPC in the hub."
  depends_on  = [google_project_service.apis]
}

resource "google_compute_network_firewall_policy_association" "vpc" {
  for_each          = google_compute_network.vpc
  name              = "${var.prefix}-${each.key}"
  attachment_target = each.value.id
  firewall_policy   = google_compute_network_firewall_policy.main.name
}

resource "google_compute_network_firewall_policy_rule" "allow_iap" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "allow-iap"
  description     = "SSH and RDP through Identity-Aware Proxy only."
  priority        = 1000
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  match {
    src_ip_ranges = [local.iap]
    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["22", "3389"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_health_checks" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "allow-health-checks"
  description     = "Google Cloud load balancer health checks."
  priority        = 1010
  direction       = "INGRESS"
  action          = "allow"

  match {
    src_ip_ranges = local.health
    layer4_configs {
      ip_protocol = "tcp"
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_from_shared" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "allow-from-shared-services"
  description     = "Shared services (monitoring, CI runners, bastions) may reach workloads."
  priority        = 1100
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  match {
    src_ip_ranges = [var.shared_cidr]
    layer4_configs {
      ip_protocol = "all"
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_workloads_to_shared" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "allow-workloads-to-shared"
  description     = "Workloads may reach shared services on HTTPS and DNS."
  priority        = 1110
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  match {
    src_ip_ranges  = values(var.workloads)
    dest_ip_ranges = [var.shared_cidr]
    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["443", "53"]
    }
    layer4_configs {
      ip_protocol = "udp"
      ports       = ["53"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "web_to_db" {
  for_each        = var.workloads
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "${each.key}-web-to-db"
  description     = "In ${each.key}, only VMs tagged web may reach VMs tagged db, on PostgreSQL."
  priority        = 1200 + index(sort(keys(var.workloads)), each.key)
  direction       = "INGRESS"
  action          = "allow"
  enable_logging  = true

  target_secure_tags {
    name = google_tags_tag_value.db[each.key].id
  }

  match {
    src_secure_tags {
      name = google_tags_tag_value.web[each.key].id
    }
    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["5432"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_internal" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "allow-same-vpc"
  description     = "VMs in the same workload may talk to each other on HTTPS."
  priority        = 1300
  direction       = "INGRESS"
  action          = "allow"

  match {
    src_ip_ranges = values(var.workloads)
    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["443", "8443"]
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "deny_ingress" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "deny-all-ingress"
  description     = "Everything not allowed above is denied and logged."
  priority        = 65000
  direction       = "INGRESS"
  action          = "deny"
  enable_logging  = true

  match {
    src_ip_ranges = ["0.0.0.0/0"]
    layer4_configs {
      ip_protocol = "all"
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "deny_malicious_egress" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "deny-known-malicious"
  description     = "Blocks traffic to IPs Google Threat Intelligence lists as malicious."
  priority        = 900
  direction       = "EGRESS"
  action          = "deny"
  enable_logging  = true

  match {
    dest_threat_intelligences = ["iplist-known-malicious-ips"]
    layer4_configs {
      ip_protocol = "all"
    }
  }
}

resource "google_compute_network_firewall_policy_rule" "allow_google_apis_egress" {
  firewall_policy = google_compute_network_firewall_policy.main.name
  rule_name       = "allow-google-apis"
  description     = "Egress to the Private Service Connect endpoint for Google APIs."
  priority        = 1000
  direction       = "EGRESS"
  action          = "allow"

  match {
    dest_ip_ranges = ["${var.psc_address}/32"]
    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["443"]
    }
  }
}

# ---------------------------------------------------------------- Shared DNS and Google APIs

resource "google_dns_managed_zone" "internal" {
  name        = "${var.prefix}-internal"
  dns_name    = var.internal_domain
  description = "Private names for shared services."
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = google_compute_network.vpc["shared"].id
    }
  }
}

# Workload VPCs resolve the internal zone through the shared VPC.
resource "google_dns_managed_zone" "internal_peering" {
  for_each    = var.workloads
  name        = "${var.prefix}-internal-${each.key}"
  dns_name    = var.internal_domain
  description = "Resolves ${var.internal_domain} through the shared services VPC."
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = google_compute_network.vpc[each.key].id
    }
  }

  peering_config {
    target_network {
      network_url = google_compute_network.vpc["shared"].id
    }
  }
}

resource "google_compute_global_address" "psc_apis" {
  name         = "${var.prefix}-psc-apis"
  purpose      = "PRIVATE_SERVICE_CONNECT"
  address_type = "INTERNAL"
  address      = var.psc_address
  network      = google_compute_network.vpc["shared"].id
}

resource "google_compute_global_forwarding_rule" "psc_apis" {
  name                  = replace("${var.prefix}psc", "-", "")
  target                = "all-apis"
  network               = google_compute_network.vpc["shared"].id
  ip_address            = google_compute_global_address.psc_apis.id
  load_balancing_scheme = ""
}

# ---------------------------------------------------------------- Guardrails and access

resource "google_org_policy_policy" "no_external_ip" {
  name   = "projects/${var.project_id}/policies/compute.vmExternalIpAccess"
  parent = "projects/${var.project_id}"

  spec {
    rules {
      deny_all = "TRUE"
    }
  }
  depends_on = [google_project_service.apis]
}

resource "google_project_iam_member" "network_admins" {
  count   = var.network_admins_group == "" ? 0 : 1
  project = var.project_id
  role    = "roles/compute.networkAdmin"
  member  = "group:${var.network_admins_group}"
}

resource "google_project_iam_member" "security_admins" {
  count   = var.security_admins_group == "" ? 0 : 1
  project = var.project_id
  role    = "roles/compute.securityAdmin"
  member  = "group:${var.security_admins_group}"
}

# ---------------------------------------------------------------- Network logs

resource "google_logging_project_bucket_config" "network" {
  project          = var.project_id
  location         = "global"
  bucket_id        = "${var.prefix}-network"
  retention_days   = var.log_retention_days
  enable_analytics = true
  description      = "Firewall, NAT, DNS and flow logs for the hub."
  depends_on       = [google_project_service.apis]
}

resource "google_logging_project_sink" "network" {
  name                   = "${var.prefix}-network"
  destination            = "logging.googleapis.com/${google_logging_project_bucket_config.network.id}"
  unique_writer_identity = true
  filter                 = "logName:(\"compute.googleapis.com%2Ffirewall\" OR \"compute.googleapis.com%2Fnat_flows\" OR \"compute.googleapis.com%2Fvpc_flows\" OR \"dns.googleapis.com%2Fdns_queries\")"
}

resource "google_project_iam_member" "sink_writer" {
  project = var.project_id
  role    = "roles/logging.bucketWriter"
  member  = google_logging_project_sink.network.writer_identity
}

resource "google_logging_log_view" "firewall" {
  name        = "firewall"
  bucket      = google_logging_project_bucket_config.network.id
  description = "Firewall decisions only."
  filter      = "LOG_ID(\"compute.googleapis.com/firewall\")"
}

resource "google_logging_metric" "denied" {
  name        = "${var.prefix}-firewall-denied"
  description = "Connections the network firewall policy denied."
  filter      = "logName:\"compute.googleapis.com%2Ffirewall\" AND jsonPayload.disposition=\"DENIED\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
  }
}

resource "google_monitoring_notification_channel" "network" {
  count        = var.alert_email == "" ? 0 : 1
  display_name = "${var.prefix} network team"
  type         = "email"
  labels       = { email_address = var.alert_email }
}

resource "google_monitoring_alert_policy" "denied_spike" {
  display_name = "${var.prefix} denied connections spike"
  combiner     = "OR"

  conditions {
    display_name = "Denied connections"
    condition_threshold {
      filter          = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.denied.name}\" AND resource.type=\"gce_subnetwork\""
      comparison      = "COMPARISON_GT"
      threshold_value = 500
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  notification_channels = google_monitoring_notification_channel.network[*].id

  documentation {
    content   = "More than 500 connections were denied in 5 minutes. A rule may be missing, or something is scanning the network. Check the firewall log view."
    mime_type = "text/markdown"
  }
}

resource "google_monitoring_dashboard" "hub" {
  dashboard_json = jsonencode({
    displayName = "${var.prefix} network hub"
    gridLayout = {
      widgets = [
        {
          title = "Denied connections"
          xyChart = { dataSets = [{ timeSeriesQuery = { timeSeriesFilter = {
            filter      = "metric.type=\"logging.googleapis.com/user/${google_logging_metric.denied.name}\""
            aggregation = { alignmentPeriod = "300s", perSeriesAligner = "ALIGN_SUM" }
          } } }] }
        },
        {
          title = "NAT allocation errors"
          xyChart = { dataSets = [{ timeSeriesQuery = { timeSeriesFilter = {
            filter      = "metric.type=\"router.googleapis.com/nat/nat_allocation_failed\""
            aggregation = { alignmentPeriod = "300s", perSeriesAligner = "ALIGN_COUNT_TRUE" }
          } } }] }
        },
      ]
    }
  })
}

# ---------------------------------------------------------------- Optional test VMs

resource "google_service_account" "test_vm" {
  count        = var.create_test_vms ? 1 : 0
  account_id   = "${var.prefix}-net-test"
  display_name = "Network test VMs"
}

resource "google_compute_instance" "test" {
  for_each     = var.create_test_vms ? var.workloads : {}
  name         = "${var.prefix}-${each.key}-test"
  zone         = "${var.region}-a"
  machine_type = "e2-micro"

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.main[each.key].id
  }

  shielded_instance_config {
    enable_secure_boot = true
  }

  metadata = { enable-oslogin = "TRUE", block-project-ssh-keys = "TRUE" }

  service_account {
    email  = google_service_account.test_vm[0].email
    scopes = ["cloud-platform"]
  }
}
