# AWS Data Lake with Athena

Encrypted raw, curated and results buckets with a Glue catalogue and crawler and an Athena workgroup with a scan limit.

**Level:** Intermediate · **Resources declared:** 18 · **Provider:** aws

## What it builds

A KMS key with rotation and a key policy for Glue and CloudWatch Logs; raw, curated and query results buckets, each private, versioned, encrypted, TLS-only and with lifecycle rules; raw and curated Glue databases; a Glue security configuration; a crawler with its own role and log group; and an Athena workgroup that enforces encryption, the results location and a per-query scan limit.

## Why this level

Intermediate: an analytics workload across storage, catalogue and query services with 18 resources (the three buckets repeat with for_each).

## Well-Architected considerations

Security: one customer-managed key for data, catalogue and logs; TLS only; no public access. Cost optimisation: lifecycle rules and a scan limit per query. Operational excellence: crawler logs and enforced workgroup settings.

## Cost and cleanup

Storage and requests by usage. Glue crawlers bill per DPU-hour while running. Athena bills per TB scanned. Empty the buckets before destroying.

## Prerequisites and permissions

An AWS account with permission to create KMS keys, IAM roles and Glue resources. Drop files under s3://<prefix>-raw-<suffix>/<table>/ for the crawler to find.

## Values you need

The wizard asks for these because they have no safe default:

- **Bucket name suffix** (`bucket_suffix`). S3 bucket names are shared by every AWS account in the world, so the buckets need an ending only you would use. Your AWS account ID works well: aws sts get-caller-identity --query Account --output text. Lowercase letters, digits and hyphens only.

Every other field is optional and starts with a default that works.

## Source

[Building a data lake on AWS](https://docs.aws.amazon.com/prescriptive-guidance/latest/defining-bucket-names-data-lakes/welcome.html) · [Athena workgroups](https://docs.aws.amazon.com/athena/latest/ug/workgroups-manage-queries-control-costs.html)
