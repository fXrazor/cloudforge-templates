output "load_balancer_dns_name" {
  description = "Point your domain's CNAME (or Route 53 alias) here."
  value       = aws_lb.main.dns_name
}

output "cluster_name" {
  description = "ECS cluster that runs the service."
  value       = aws_ecs_cluster.main.name
}
