# Kubernetes Blue-Green Release

Blue and green deployments behind one live service and ingress, so a release switches traffic in one step and back.

**Level:** Intermediate · **Resources declared:** 12 · **Provider:** kubernetes

## What it builds

A namespace with a resource quota; a service account; a config map; blue and green deployments (non-root, read-only root filesystem, probes, limits) each with its own test service, autoscaler and disruption budget; a live service whose selector follows live_colour; an ingress for your host name with optional TLS; and network policies that only admit traffic from the ingress controller.

## Why this level

Intermediate: a release strategy with traffic switching, autoscaling and disruption budgets, in 12 resources (the colours repeat with for_each).

## Well-Architected considerations

Reliability: instant rollback, disruption budgets and probes. Security: deny-by-default network policies, restricted pods. Operational excellence: each colour can be tested on its own service before it goes live.

## Cost and cleanup

Both colours run at once, so the app uses twice its usual capacity. Scale the idle colour down after a release if you need the room.

## Prerequisites and permissions

A cluster with an ingress controller (the default class is nginx) and a network-policy-enforcing CNI, and a kubeconfig pointing at it.

## Values you need

The wizard asks for these because they have no safe default:

- **Host name** (`hostname`). The ingress needs the host name your users will type, and only you know which domain that is. A name in a DNS zone you control. After creating, point it at the ingress controller's external address (kubectl get ingress -n <namespace>).

Every other field is optional and starts with a default that works.

## Source

[Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/) · [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/)
