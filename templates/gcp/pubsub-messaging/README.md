# Google Cloud Pub/Sub with Dead-Lettering

A Pub/Sub topic and worker subscription with retry backoff, a dead-letter topic and a dedicated worker identity.

**Level:** Basic · **Resources declared:** 8 · **Provider:** gcp

## What it builds

An events topic, a worker subscription with exponential retry backoff and a dead-letter policy, a dead-letter topic with a review subscription, the IAM bindings the Pub/Sub service agent needs to move failed messages, and a worker service account allowed to pull.

## Why this level

Basic: one concept (reliable asynchronous messaging) with eight resources and no network.

## Well-Architected considerations

Reliability: backoff and dead-lettering stop poison messages blocking the queue. Security: a dedicated least-privilege worker identity.

## Cost and cleanup

Pub/Sub bills per TiB of throughput with a free tier; retained messages add storage.

## Prerequisites and permissions

A Google Cloud project with the Pub/Sub API enabled, and Pub/Sub Admin plus Service Account Admin.

## Values you need

The wizard asks for these because they have no safe default:

- **Google Cloud project ID** (`project_id`). Every Google Cloud resource belongs to a project, and only you know which one to use. Console: the project picker at the top shows the ID column (not the name or number). CLI: gcloud projects list, or gcloud config get-value project for the current one. The wizard does not store it: after creating, set project_id in terraform.tfvars (or TF_VAR_project_id) before you plan.

Every other field is optional and starts with a default that works.

Cloud account IDs (`project_id`) are never stored in a template or written by the wizard. Set them in terraform.tfvars, or as TF_VAR_ environment variables, before you plan.

## Source

[Dead-letter topics](https://cloud.google.com/pubsub/docs/handling-failures) · [Pub/Sub overview](https://cloud.google.com/pubsub/docs/overview)
