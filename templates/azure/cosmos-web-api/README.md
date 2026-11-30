# Azure Web API with Private Cosmos DB

An App Service API that reaches Cosmos DB through a private endpoint with Entra ID data access and no keys.

**Level:** Intermediate · **Resources declared:** 17 · **Provider:** azure

## What it builds

A virtual network with an app integration subnet and a private endpoint subnet; a Cosmos DB account with public access off, key authentication off and continuous backup; a database and an autoscale container; a private endpoint and private DNS zone; a Linux web app with VNet integration and a system-assigned identity granted the Cosmos DB Built-in Data Contributor role; and Application Insights plus diagnostic logs for both.

## Why this level

Intermediate: a two-tier workload with private networking and data-plane RBAC. It declares 17 resources.

## Well-Architected considerations

Security: no database keys, no public database endpoint, HTTPS and TLS 1.2 only. Reliability: continuous backup and health checks. Performance: autoscale throughput and a partition key chosen up front.

## Cost and cleanup

The App Service plan bills hourly. Cosmos DB bills for the highest RU/s reached each hour plus storage. Destroying the account deletes its data.

## Prerequisites and permissions

An Azure subscription and permission to create role assignments. Your app code should use the Cosmos DB SDK with DefaultAzureCredential and the COSMOS_ENDPOINT setting.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique web app name** (`web_app_name`). Web app names are global DNS names (<name>.azurewebsites.net), so CloudForge cannot pick one that is guaranteed to be free. Must be unique across all of Azure, not only your account, because it becomes part of a public DNS name. Use 2-60 letters, digits and hyphens. Check it is free with az webapp list --query "[].name" or try it in the portal Create Web App page.
- **Globally unique Cosmos DB account name** (`cosmos_account_name`). Cosmos DB account names are global DNS names (<name>.documents.azure.com), so CloudForge cannot pick one that is guaranteed to be free. 3-44 lowercase letters, digits and hyphens. Must be unique across all of Azure, not only your account, because it becomes part of a public DNS name. Check: az cosmosdb check-name-exists --name <name> (false means it is free).

Every other field is optional and starts with a default that works.

## Source

[Cosmos DB private endpoints](https://learn.microsoft.com/en-us/azure/cosmos-db/how-to-configure-private-endpoints) · [Cosmos DB data plane RBAC](https://learn.microsoft.com/en-us/azure/cosmos-db/nosql/security/how-to-grant-data-plane-role-based-access)
