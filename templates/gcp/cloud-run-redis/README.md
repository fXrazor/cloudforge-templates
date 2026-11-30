# Google Cloud Run with Memorystore Redis

A Cloud Run service that reaches a highly available Redis cache over Direct VPC egress, with the auth string in Secret Manager.

**Level:** Intermediate · **Resources declared:** 15 · **Provider:** gcp

## What it builds

The required APIs; a VPC with a private subnet, Cloud Router and Cloud NAT; a Memorystore Redis instance with AUTH and in-transit encryption; a Secret Manager secret holding the auth string, readable only by the app; an Artifact Registry repository; a service account; a Cloud Run service with Direct VPC egress, health probes and scaling limits; optional public access; and an alert on Redis memory use.

## Why this level

Intermediate: a serverless app with a private cache, its own network and secrets handling, in 15 resources.

## Well-Architected considerations

Reliability: zone-redundant Redis and Cloud Run. Security: Redis is private with AUTH and TLS, the secret is scoped to the app identity, the service is private by default. Performance: a cache in the same region.

## Cost and cleanup

Memorystore bills per GB-hour whether used or not, and Cloud NAT hourly. Cloud Run bills per request and instance time.

## Prerequisites and permissions

A Google Cloud project with billing on, and roles to enable APIs, create networks, Redis, secrets and Cloud Run services (Editor plus Secret Manager Admin works for testing).

## Values you need

The wizard asks for these because they have no safe default:

- **Google Cloud project ID** (`project_id`). Every Google Cloud resource belongs to a project, and only you know which one to use. Console: the project picker at the top shows the ID column (not the name or number). CLI: gcloud projects list, or gcloud config get-value project for the current one. The wizard does not store it: after creating, set project_id in terraform.tfvars (or TF_VAR_project_id) before you plan.

Every other field is optional and starts with a default that works.

Cloud account IDs (`project_id`) are never stored in a template or written by the wizard. Set them in terraform.tfvars, or as TF_VAR_ environment variables, before you plan.

## Source

[Direct VPC egress](https://cloud.google.com/run/docs/configuring/vpc-direct-vpc) · [Memorystore for Redis](https://cloud.google.com/memorystore/docs/redis/memorystore-for-redis-overview)
