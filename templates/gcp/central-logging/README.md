# Google Cloud Central Logging and Security Alerts

Organisation log sinks into CMEK log buckets, a SIEM export, a locked archive, data access audit settings and CIS-style security alerts.

**Level:** Advanced · **Resources declared:** 48 · **Provider:** gcp

## What it builds

Two CMEK-encrypted, analytics-enabled log buckets (audit and platform) with a BigQuery link and an auditors view; organisation sinks for audit logs, everything else (without debug noise), a SIEM Pub/Sub export and a locked, CMEK-encrypted Archive-class bucket with a retention policy; writer IAM for each sink; organisation audit configuration for admin reads everywhere and data access on Secret Manager and Cloud KMS; organisation policies forbidding audit logging exemptions and requiring detailed audit logging; a monitoring scope over the projects you list; and eight log-based metrics with alerts (owner changes, audit config changes, custom role changes, firewall changes, service account keys, sink changes, organisation policy changes, key destruction), plus a dashboard.

## Why this level

Advanced: organisation-wide logging, retention, export and detection, covering the CIS Google Cloud logging and monitoring controls. It declares 48 resources.

## Well-Architected considerations

Security: every audit log is captured, encrypted with your keys, kept immutably and alerted on. Operational excellence: one place to search the whole organisation with SQL. Cost optimisation: debug logs are excluded and the archive uses the cheapest storage class.

## Cost and cleanup

Log storage beyond the free 30 days, Pub/Sub delivery to your SIEM, archive storage and data access logs (enable more services carefully, they can be large).

## Prerequisites and permissions

Organization Administrator, Logging Admin and Organization Policy Administrator at the organisation, plus Owner on the logging project. The KMS keys have prevent_destroy set, and the archive retention policy prevents deleting logs early.

## Values you need

The wizard asks for these because they have no safe default:

- **Organisation ID** (`org_id`). Organisation-level settings attach to your organisation, and only you can name it. CLI: gcloud organizations list (ID column). Console: IAM & Admin, Settings, Organization ID. You need Organization Administrator to apply this template. Like project_id, it is set in terraform.tfvars before you plan.
- **Google Cloud project ID** (`project_id`). Every Google Cloud resource belongs to a project, and only you know which one to use. Console: the project picker at the top shows the ID column (not the name or number). CLI: gcloud projects list, or gcloud config get-value project for the current one. The wizard does not store it: after creating, set project_id in terraform.tfvars (or TF_VAR_project_id) before you plan.
- **Globally unique archive bucket name** (`archive_bucket_name`). Bucket names are shared by every Google Cloud customer, so CloudForge cannot pick one that is guaranteed to be free. 3-63 lowercase letters, digits, hyphens or underscores, unique across all of Google Cloud. Adding your project ID makes a clash unlikely.
- **Security alert email** (`alert_email`). The security alerts need somewhere to go, and only you know which mailbox your security team watches. Use the security team mailbox.

Every other field is optional and starts with a default that works.

Cloud account IDs (`org_id`, `project_id`) are never stored in a template or written by the wizard. Set them in terraform.tfvars, or as TF_VAR_ environment variables, before you plan.

## Source

[Aggregated sinks](https://cloud.google.com/logging/docs/export/aggregated_sinks) · [Log Analytics](https://cloud.google.com/logging/docs/log-analytics) · [CIS Google Cloud benchmark logging and monitoring](https://cloud.google.com/security-command-center/docs/how-to-use-security-health-analytics)
