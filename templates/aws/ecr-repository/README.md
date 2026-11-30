# AWS ECR Container Registry

A private ECR repository with immutable tags, scan on push, KMS encryption and automatic clean-up.

**Level:** Basic · **Resources declared:** 4 · **Provider:** aws

## What it builds

A KMS key, an ECR repository with immutable tags, scan on push and KMS encryption, a lifecycle policy that removes untagged images after a day and keeps only the newest tagged ones, and an optional repository policy for cross-account pulls.

## Why this level

Basic: one concept (store container images safely) with three resources.

## Well-Architected considerations

Security: immutable tags stop a release being overwritten, every push is scanned, images are encrypted with your key. Cost optimisation: automatic clean-up of old images.

## Cost and cleanup

Storage per GB-month and the KMS key. Basic scanning on push has no charge.

## Prerequisites and permissions

An AWS account and Docker or another OCI client to push images.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Amazon ECR private repositories](https://docs.aws.amazon.com/AmazonECR/latest/userguide/Repositories.html) · [ECR lifecycle policies](https://docs.aws.amazon.com/AmazonECR/latest/userguide/LifecyclePolicies.html)
