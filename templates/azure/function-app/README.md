# Azure Functions Flex Consumption

A Flex Consumption function app that reaches its storage with a managed identity instead of keys.

**Level:** Basic · **Resources declared:** 8 · **Provider:** azure

## What it builds

A resource group, a storage account with shared keys disabled, a deployment container, a Flex Consumption plan and function app, Application Insights backed by Log Analytics, and a role assignment that lets the app use its storage through its system-assigned identity.

## Why this level

Basic: one concept (event-driven code with no servers) with eight resources and no network to design.

## Well-Architected considerations

Security: no storage keys anywhere, HTTPS only, TLS 1.2. Cost optimisation: pay per execution with scale to zero. Operational excellence: Application Insights traces every invocation.

## Cost and cleanup

Flex Consumption bills per execution and GB-second while functions run, with no idle charge for on-demand instances. Storage and telemetry bill by usage.

## Prerequisites and permissions

An Azure subscription, permission to create role assignments on the resource group, and Azure Functions Core Tools to publish code.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique storage account name** (`storage_account_name`). Storage account names are global DNS names, so CloudForge cannot pick one that is guaranteed to be free. Must be unique across all of Azure because it becomes <name>.blob.core.windows.net. Use 3-24 lowercase letters and digits only (no hyphens). Check: az storage account check-name --name <name>

Every other field is optional and starts with a default that works.

## Source

[Flex Consumption plan](https://learn.microsoft.com/en-us/azure/azure-functions/flex-consumption-plan) · [Identity-based connections](https://learn.microsoft.com/en-us/azure/azure-functions/functions-identity-based-connections-tutorial)
