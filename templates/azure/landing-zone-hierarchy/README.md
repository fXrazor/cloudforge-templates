# Azure Landing Zone Management Groups

A Cloud Adoption Framework style management group hierarchy with policy, a custom role, central activity logs, an archive and budgets.

**Level:** Advanced · **Resources declared:** 44 · **Provider:** azure

## What it builds

A management group tree (root, Platform with Management, Connectivity and Identity, Landing zones with Corp and Online, Sandbox, Decommissioned) and placement of the subscriptions you list. Custom policies deny SSH and RDP from the internet and require a cost tag on resource groups; a custom initiative bundles them with built-in storage and SQL controls. Assignments cover allowed regions, the baseline, no public IPs in Corp and Identity, WAF for Online, blocked resource types in Sandbox, a freeze on Decommissioned, and a DeployIfNotExists policy (with its identity, roles and remediation) that streams every subscription's activity log to a central, locked Log Analytics workspace, which also exports to a geo-redundant archive with cool and archive tiers. A custom application owner role, optional admin and security reader groups, management group and subscription budgets, and alerts on removed locks and policy assignments complete it.

## Why this level

Advanced: organisation-wide governance across management groups and subscriptions, with policy as code, central logging and cost control. It declares 44 resources.

## Well-Architected considerations

Security: guardrails applied above subscriptions so teams cannot opt out. Operational excellence: every subscription logs to one place automatically. Cost optimisation: budgets at two levels and a sandbox that cannot buy expensive services. Reliability: the logging resource group is locked.

## Cost and cleanup

Management groups, policy and budgets are free. Log Analytics bills per GB of activity logs (usually small) and the archive account per GB stored, mostly at archive tier.

## Prerequisites and permissions

Owner at the tenant root management group (or Management Group Contributor plus Resource Policy Contributor and User Access Administrator at the root), and elevated access to move subscriptions. Run it from your management subscription.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Azure landing zone design areas](https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/ready/landing-zone/design-areas) · [Management group hierarchy](https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/ready/landing-zone/design-area/resource-org-management-groups) · [Azure Policy built-in definitions](https://learn.microsoft.com/en-us/azure/governance/policy/samples/built-in-policies)
