# Kubernetes Scheduled Job

A hardened CronJob with its own service account, config map, time zone, history limits and resource limits.

**Level:** Basic · **Resources declared:** 3 · **Provider:** kubernetes

## What it builds

A service account without an auto-mounted token, a config map exposed as environment variables, and a CronJob that forbids overlapping runs, keeps three successful and three failed runs, times out after an hour, cleans up finished pods after a day, and runs as non-root with a read-only root filesystem and no capabilities.

## Why this level

Basic: one concept (run work on a schedule) with three resources in an existing namespace.

## Well-Architected considerations

Reliability: no overlapping runs, retries, deadlines. Security: restricted pod security settings and no API token. Cost optimisation: CPU and memory limits and automatic clean-up.

## Cost and cleanup

Uses existing cluster capacity only while the job runs.

## Prerequisites and permissions

A cluster running Kubernetes 1.27 or later, a kubeconfig whose current context points at it, and permission to create CronJobs in the namespace.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[CronJob](https://kubernetes.io/docs/concepts/workloads/controllers/cron-jobs/) · [Pod security standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/)
