output "organisational_unit_ids" {
  description = "IDs of the new OUs. Move accounts into them with aws organizations move-account."
  value = {
    security       = aws_organizations_organizational_unit.security.id
    infrastructure = aws_organizations_organizational_unit.infrastructure.id
    workloads      = aws_organizations_organizational_unit.workloads.id
    sandbox        = aws_organizations_organizational_unit.sandbox.id
  }
}

output "central_vault_arn" {
  description = "Central backup vault every daily backup is copied to."
  value       = aws_backup_vault.central.arn
}

output "dr_vault_arn" {
  description = "Backup vault in the second Region."
  value       = aws_backup_vault.dr.arn
}

output "trail_bucket" {
  description = "Bucket holding the organisation CloudTrail."
  value       = aws_s3_bucket.trail.id
}

output "security_topic_arn" {
  description = "SNS topic for security alerts. Subscribe your chat or ticketing tool to it."
  value       = aws_sns_topic.security.arn
}
