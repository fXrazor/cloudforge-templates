output "bucket_arn" {
  description = "ARN of the bucket, for IAM policies."
  value       = aws_s3_bucket.main.arn
}

output "kms_key_arn" {
  description = "ARN of the key that encrypts the bucket. Readers need kms:Decrypt on it."
  value       = aws_kms_key.bucket.arn
}
