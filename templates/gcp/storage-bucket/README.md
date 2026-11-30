# Google Cloud Storage Bucket

A private regional bucket with uniform access, public access prevention, versioning and lifecycle rules.

**Level:** Basic · **Resources declared:** 2 · **Provider:** gcp

## What it builds

A regional Cloud Storage bucket with uniform bucket-level access, public access prevention enforced, versioning, a 7-day soft delete policy, lifecycle rules for old versions and stalled uploads, labels, and an optional reader binding.

## Why this level

Basic: one concept (store data privately) with two resources.

## Well-Architected considerations

Security: no public access is possible and access is IAM only. Reliability: versioning and soft delete recover mistakes. Cost optimisation: old versions are removed automatically.

## Cost and cleanup

Standard storage per GB-month and operations. Versions and soft-deleted objects count toward storage while kept.

## Prerequisites and permissions

A Google Cloud project with the Cloud Storage API enabled, and Storage Admin on the project.

## Values you need

The wizard asks for these because they have no safe default:

- **Google Cloud project ID** (`project_id`). Every Google Cloud resource belongs to a project, and only you know which one to use. Console: the project picker at the top shows the ID column (not the name or number). CLI: gcloud projects list, or gcloud config get-value project for the current one. The wizard does not store it: after creating, set project_id in terraform.tfvars (or TF_VAR_project_id) before you plan.
- **Globally unique bucket name** (`bucket_name`). Bucket names are shared by every Google Cloud customer, so CloudForge cannot pick one that is guaranteed to be free. Bucket names are global across all of Google Cloud. Use 3-63 lowercase letters, digits, hyphens or underscores. Adding your project ID makes a clash unlikely. Check: gcloud storage buckets describe gs://<name> (a 404 means it is free).

Every other field is optional and starts with a default that works.

Cloud account IDs (`project_id`) are never stored in a template or written by the wizard. Set them in terraform.tfvars, or as TF_VAR_ environment variables, before you plan.

## Source

[Cloud Storage best practices](https://cloud.google.com/storage/docs/best-practices) · [Public access prevention](https://cloud.google.com/storage/docs/public-access-prevention)
