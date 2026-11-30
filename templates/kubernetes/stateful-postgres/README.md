# Kubernetes PostgreSQL StatefulSet

A single-instance PostgreSQL StatefulSet with persistent storage, quotas, probes and network policies that only admit chosen namespaces.

**Level:** Intermediate · **Resources declared:** 12 · **Provider:** kubernetes

## What it builds

A namespace with a resource quota and limit range; a service account without an API token; a config map; a headless service and a client service; a priority class so the database is evicted last; a StatefulSet running PostgreSQL as non-root with a persistent volume claim, readiness and liveness probes and resource limits; and network policies that deny all traffic except DNS and connections from the namespaces you choose.

## Why this level

Intermediate: a stateful workload with storage, scheduling priority, quotas and network isolation, in 12 resources.

## Well-Architected considerations

Reliability: stable identity and storage, probes and a high priority class. Security: deny-by-default network policies, non-root, no API token, password only in a secret. Cost optimisation: quotas and limits.

## Cost and cleanup

Uses cluster capacity plus the persistent volume. Deleting the StatefulSet keeps the volume; delete the claim to remove the data.

## Prerequisites and permissions

A cluster with a CNI that enforces network policies (Calico, Cilium, Azure CNI with policy and so on), a default or named storage class, and a kubeconfig pointing at it. This is a single instance: use a managed database or an operator for high availability.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[StatefulSets](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/) · [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)
