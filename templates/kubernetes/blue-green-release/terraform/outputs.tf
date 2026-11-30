output "live_colour" {
  description = "Release currently serving traffic. Change live_colour and apply to switch."
  value       = var.live_colour
}

output "test_services" {
  description = "Per-release services for smoke tests, e.g. kubectl port-forward svc/<name> 8080:80."
  value       = [for s in kubernetes_service_v1.release : s.metadata[0].name]
}
