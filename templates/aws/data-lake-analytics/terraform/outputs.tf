output "raw_bucket" {
  description = "Drop source files here; the crawler turns each folder into a table."
  value       = aws_s3_bucket.zone["raw"].bucket
}

output "curated_bucket" {
  description = "Write cleaned, partitioned data here (Parquet recommended)."
  value       = aws_s3_bucket.zone["curated"].bucket
}

output "athena_workgroup" {
  description = "Run queries in this workgroup so the scan limit and encryption apply."
  value       = aws_athena_workgroup.analysts.name
}
