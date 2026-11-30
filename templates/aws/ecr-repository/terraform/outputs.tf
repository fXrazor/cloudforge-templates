output "repository_url" {
  description = "Push with: docker push <repository_url>:<tag> after aws ecr get-login-password."
  value       = aws_ecr_repository.main.repository_url
}
