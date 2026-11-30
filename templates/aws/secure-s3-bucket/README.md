# AWS Secure S3 Bucket

A private S3 bucket with KMS encryption, versioning, TLS-only access and lifecycle clean-up.

**Level:** Basic · **Resources declared:** 9 · **Provider:** aws

## What it builds

A customer-managed KMS key with rotation and an alias, and an S3 bucket with owner-enforced object ownership, all public access blocked, versioning, SSE-KMS with Bucket Keys, a lifecycle rule that expires old versions and aborts stalled uploads, and a bucket policy that refuses requests not made over TLS.

## Why this level

Basic: one concept (store data safely) with nine resources and no network.

## Well-Architected considerations

Security: encryption with your own key, no public access, TLS only. Reliability: versioning recovers overwritten or deleted objects. Cost optimisation: old versions and stalled uploads are cleaned up automatically.

## Cost and cleanup

S3 storage and requests by usage, plus about $1 a month for the KMS key and its requests (Bucket Keys reduce these). Empty the bucket, including versions, before destroying it.

## Prerequisites and permissions

An AWS account with permission to create KMS keys and S3 buckets.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique bucket name** (`bucket_name`). S3 bucket names are shared by every AWS account in the world, so CloudForge cannot pick one that is guaranteed to be free. Use 3-63 lowercase letters, digits, dots or hyphens. Adding your account ID or a random suffix makes a clash unlikely. Check: aws s3api head-bucket --bucket <name> (a 404 means it is free).

Every other field is optional and starts with a default that works.

## Source

[S3 security best practices](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html) · [S3 Bucket Keys](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucket-key.html)
