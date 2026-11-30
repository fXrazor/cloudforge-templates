# Azure Key Vault with Audit Logs

A locked-down Key Vault using Azure RBAC, purge protection and audit logs to Log Analytics.

**Level:** Basic · **Resources declared:** 5 · **Provider:** azure

## What it builds

A resource group, a Key Vault that uses Azure role-based access control instead of access policies, a role assignment that makes whoever runs Terraform a Key Vault Administrator, and a Log Analytics workspace that receives every audit event through a diagnostic setting. Purge protection and soft delete stop secrets being destroyed by mistake, and the firewall denies public traffic by default.

## Why this level

Basic: one concept (a secret store and who may use it) in one resource group, with five resources and no network to design. It is the first step before any workload that needs secrets.

## Well-Architected considerations

Security: RBAC, deny-by-default network rules, purge protection and full audit logging. Operational excellence: every read and write of a secret is queryable in Log Analytics.

## Cost and cleanup

Standard tier Key Vault bills per 10,000 operations, and Log Analytics per GB ingested; light use costs pennies a day. Purge protection keeps the vault name reserved for the 7-day retention period after you delete it.

## Prerequisites and permissions

An Azure subscription and permission to create role assignments (Owner, or User Access Administrator plus Contributor) on the resource group.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique Key Vault name** (`vault_name`). Key Vault names are global DNS names (<name>.vault.azure.net), so CloudForge cannot pick one that is guaranteed to be free. Must be unique across all of Azure, not only your account, because it becomes part of a public DNS name. Use 3-24 letters, digits and hyphens, starting with a letter. Check it is free with az keyvault check-name --name <name> (or try it in the portal).

Every other field is optional and starts with a default that works.

## Source

[Key Vault security](https://learn.microsoft.com/en-us/azure/key-vault/general/secure-key-vault) · [Key Vault RBAC](https://learn.microsoft.com/en-us/azure/key-vault/general/rbac-guide)
