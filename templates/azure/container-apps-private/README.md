# Azure Container Apps in a Private Network

An internal Container Apps environment in your own VNet, pulling from a private registry and reading secrets from a private Key Vault.

**Level:** Intermediate · **Resources declared:** 25 · **Provider:** azure

## What it builds

A virtual network with a delegated apps subnet (with an NSG) and a private endpoint subnet; an internal-only Container Apps environment and its private DNS zone; a Premium container registry and a Key Vault, each reached only through a private endpoint and private DNS zone; a user-assigned identity with AcrPull and Key Vault Secrets User; Log Analytics and Application Insights; vault audit logs; and an API container app with health probes and HTTP scaling.

## Why this level

Intermediate: one workload across several services, with its own network design (two subnets, three private DNS zones, private endpoints) and identity wiring. It declares 25 resources.

## Well-Architected considerations

Security: nothing is reachable from the internet, registry and vault have public access off, the app uses a managed identity instead of keys. Reliability: zone-redundant environment and at least two replicas. Operational excellence: logs, traces and vault audit events in one workspace.

## Cost and cleanup

Premium ACR is the largest fixed cost (about $1.70 a day). Container Apps bills per vCPU-second while replicas run. Log Analytics bills per GB.

## Prerequisites and permissions

An Azure subscription, permission to create role assignments, and a way to reach the private network (VPN, Bastion or a jump box) to call the internal API.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique registry name** (`registry_name`). Registry names are global DNS names (<name>.azurecr.io), so CloudForge cannot pick one that is guaranteed to be free. Must be unique across all of Azure, not only your account, because it becomes part of a public DNS name. Use 5-50 letters and digits only (no hyphens). Check it is free with az acr check-name --name <name>.
- **Globally unique Key Vault name** (`vault_name`). Key Vault names are global DNS names (<name>.vault.azure.net), so CloudForge cannot pick one that is guaranteed to be free. Must be unique across all of Azure, not only your account, because it becomes part of a public DNS name. Use 3-24 letters, digits and hyphens, starting with a letter. Check it is free with az keyvault check-name --name <name> (or try it in the portal).

Every other field is optional and starts with a default that works.

## Source

[Container Apps networking](https://learn.microsoft.com/en-us/azure/container-apps/networking) · [Private endpoints for ACR](https://learn.microsoft.com/en-us/azure/container-registry/container-registry-private-link)
