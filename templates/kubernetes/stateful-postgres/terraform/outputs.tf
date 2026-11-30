output "host" {
  description = "Connect from client namespaces to this host on port 5432."
  value       = "${kubernetes_service_v1.db.metadata[0].name}.${kubernetes_namespace_v1.db.metadata[0].name}.svc.cluster.local"
}
