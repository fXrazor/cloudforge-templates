# Azure Service Bus Queue Worker

A Service Bus queue processed by a Flex Consumption function, with identity-only access, dead-letter alerts and backlog alerts.

**Level:** Intermediate · **Resources declared:** 17 · **Provider:** azure

## What it builds

A Service Bus Standard namespace with local (SAS) authentication turned off and a queue with dead-lettering; a Flex Consumption function app whose identity may receive from the queue and use its storage; a user-assigned identity for producers with Send rights only; Log Analytics, Application Insights and namespace diagnostic logs; and an action group with alerts for dead-lettered messages and a growing backlog.

## Why this level

Intermediate: a complete asynchronous workload (producer identity, queue, worker, monitoring) with 17 resources and role wiring between them.

## Well-Architected considerations

Reliability: retries, dead-lettering and backlog alerts. Security: no connection strings anywhere; producers can only send and the worker can only receive. Cost optimisation: the worker scales to zero.

## Cost and cleanup

Service Bus Standard has a small base charge plus operations. Functions bill per execution. Telemetry bills per GB.

## Prerequisites and permissions

An Azure subscription, permission to create role assignments, and Azure Functions Core Tools to publish the worker code.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique Service Bus namespace name** (`namespace_name`). Namespace names are global DNS names (<name>.servicebus.windows.net), so CloudForge cannot pick one that is guaranteed to be free. 6-50 letters, digits and hyphens, starting with a letter. Must be unique across all of Azure, not only your account, because it becomes part of a public DNS name. Check: az servicebus namespace exists --name <name>.
- **Globally unique storage account name** (`storage_account_name`). Storage account names are global DNS names, so CloudForge cannot pick one that is guaranteed to be free. 3-24 lowercase letters and digits only (no hyphens). Must be unique across all of Azure, not only your account, because it becomes part of a public DNS name. Check: az storage account check-name --name <name>.

Every other field is optional and starts with a default that works.

## Source

[Service Bus queues](https://learn.microsoft.com/en-us/azure/service-bus-messaging/service-bus-queues-topics-subscriptions) · [Service Bus trigger with identity](https://learn.microsoft.com/en-us/azure/azure-functions/functions-bindings-service-bus-trigger)
