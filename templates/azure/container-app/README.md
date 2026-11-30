# Azure Container App

A public HTTPS container on Azure Container Apps that scales to zero, with logs in Log Analytics.

**Level:** Basic · **Resources declared:** 4 · **Provider:** azure

## What it builds

A resource group, a Log Analytics workspace, a Container Apps environment and one container app with external HTTPS ingress, a system-assigned identity, a liveness probe and an HTTP scale rule that scales from zero to the maximum you choose.

## Why this level

Basic: one concept (run a container without managing servers) with four resources and no network to design.

## Well-Architected considerations

Cost optimisation: scale to zero. Reliability: liveness probe and automatic restarts. Operational excellence: console and system logs in Log Analytics. Security: the app gets a managed identity for later access to Key Vault or a registry.

## Cost and cleanup

Consumption billing applies only while replicas run; the environment itself has no fixed charge. Log Analytics bills per GB ingested. Destroy with terraform destroy when finished.

## Prerequisites and permissions

An Azure subscription with the Microsoft.App and Microsoft.OperationalInsights resource providers registered (az provider register -n Microsoft.App).

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Azure Container Apps overview](https://learn.microsoft.com/en-us/azure/container-apps/overview) · [Scaling in Container Apps](https://learn.microsoft.com/en-us/azure/container-apps/scale-app)
