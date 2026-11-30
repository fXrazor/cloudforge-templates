# Google Cloud VPC Service Controls Perimeter

A service perimeter around sensitive projects with access levels, restricted-VIP networking, organisation policies and CMEK security logs.

**Level:** Advanced · **Resources declared:** 43 · **Provider:** gcp

## What it builds

The access policy (or your existing one), corporate network and break-glass access levels, and a regular service perimeter around the projects you list, in dry-run until you enforce it, restricting the APIs you choose and allowing reads of Google public datasets. Organisation policies require OS Login and Shielded VMs, block serial ports, default networks, service account keys, public buckets, public Cloud SQL and external VM IPs, restrict locations and VPC peering, and optionally domain-restricted sharing. A restricted-workloads folder requires CMEK. A restricted-access network sends every googleapis.com name to the restricted VIP and denies all other egress. An organisation sink sends audit and perimeter logs to a CMEK-encrypted, analytics-enabled log bucket with a BigQuery link, a violations log view, a metric, an alert and essential contacts.

## Why this level

Advanced: organisation-wide data exfiltration controls combining perimeter policy, organisation policy, private network design and security logging. It declares 43 resources.

## Well-Architected considerations

Security: data in protected services cannot be copied out of the perimeter even with valid credentials. Operational excellence: dry-run first, with a dedicated violations view and alert. Reliability: break-glass access is built in so you cannot lock yourself out.

## Cost and cleanup

The controls are free. Log bucket storage beyond 30 days, the KMS key and flow logs bill by usage.

## Prerequisites and permissions

Organization Administrator, Access Context Manager Admin and Organization Policy Administrator at the organisation, plus Owner on the security project. Some organisation policies can break existing workloads; read each one and test in a non-production folder first. The log encryption key has prevent_destroy set.

## Values you need

The wizard asks for these because they have no safe default:

- **Organisation ID** (`org_id`). Organisation-level settings attach to your organisation, and only you can name it. CLI: gcloud organizations list (ID column). Console: IAM & Admin, Settings, Organization ID. You need Organization Administrator to apply this template. Like project_id, it is set in terraform.tfvars before you plan.
- **Google Cloud project ID** (`project_id`). Every Google Cloud resource belongs to a project, and only you know which one to use. Console: the project picker at the top shows the ID column (not the name or number). CLI: gcloud projects list, or gcloud config get-value project for the current one. The wizard does not store it: after creating, set project_id in terraform.tfvars (or TF_VAR_project_id) before you plan.
- **Security email** (`security_email`). Google sends security notifications for the organisation here, and the violation alert needs somewhere to go. Use the security team mailbox.

Every other field is optional and starts with a default that works.

Cloud account IDs (`org_id`, `project_id`) are never stored in a template or written by the wizard. Set them in terraform.tfvars, or as TF_VAR_ environment variables, before you plan.

## Source

[VPC Service Controls overview](https://cloud.google.com/vpc-service-controls/docs/overview) · [Dry-run mode](https://cloud.google.com/vpc-service-controls/docs/dry-run-mode) · [Private Google Access with VPC Service Controls](https://cloud.google.com/vpc-service-controls/docs/set-up-private-connectivity)
