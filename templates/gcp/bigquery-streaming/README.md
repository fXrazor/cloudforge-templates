# Google Cloud Pub/Sub to BigQuery Streaming

Events published to Pub/Sub stream straight into a partitioned BigQuery table, with dead-lettering and an alert.

**Level:** Intermediate · **Resources declared:** 15 · **Provider:** gcp

## What it builds

The required APIs; a BigQuery dataset and a day-partitioned, clustered events table; an events topic and a BigQuery subscription that writes each message as a row; a dead-letter topic and review subscription; the IAM the Pub/Sub service agent needs; a publisher service account; an optional analyst binding; and an alert on dead-lettered messages.

## Why this level

Intermediate: a streaming analytics pipeline across two services with service-agent IAM, in 15 resources.

## Well-Architected considerations

Reliability: retries and dead-lettering, no custom code to fail. Cost optimisation: partition expiry and clustering cut storage and scan costs. Security: a dedicated publisher identity and read-only analyst access.

## Cost and cleanup

Pub/Sub per TiB, BigQuery storage per GB-month and queries per TiB scanned. Deleting the dataset deletes its data.

## Prerequisites and permissions

A Google Cloud project with billing on, and BigQuery Admin, Pub/Sub Admin and Monitoring Editor roles (or Editor for testing).

## Values you need

The wizard asks for these because they have no safe default:

- **Google Cloud project ID** (`project_id`). Every Google Cloud resource belongs to a project, and only you know which one to use. Console: the project picker at the top shows the ID column (not the name or number). CLI: gcloud projects list, or gcloud config get-value project for the current one. The wizard does not store it: after creating, set project_id in terraform.tfvars (or TF_VAR_project_id) before you plan.

Every other field is optional and starts with a default that works.

Cloud account IDs (`project_id`) are never stored in a template or written by the wizard. Set them in terraform.tfvars, or as TF_VAR_ environment variables, before you plan.

## Source

[BigQuery subscriptions](https://cloud.google.com/pubsub/docs/bigquery) · [Partitioned tables](https://cloud.google.com/bigquery/docs/partitioned-tables)
