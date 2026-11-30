output "hub_id" {
  description = "Network Connectivity Center hub. Attach more VPC spokes to it, in the center or edge group."
  value       = google_network_connectivity_hub.main.id
}

output "network_ids" {
  description = "VPC network IDs, by name."
  value       = { for k, v in google_compute_network.vpc : k => v.id }
}

output "firewall_policy" {
  description = "Network firewall policy shared by every VPC."
  value       = google_compute_network_firewall_policy.main.id
}

output "tag_values" {
  description = "Secure tag values to bind to VMs, by workload VPC (web and db)."
  value       = { for k in keys(var.workloads) : k => { web = google_tags_tag_value.web[k].id, db = google_tags_tag_value.db[k].id } }
}
