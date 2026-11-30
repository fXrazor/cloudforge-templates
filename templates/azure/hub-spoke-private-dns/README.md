# Azure Hub and Spoke with Private DNS Resolver

A hub network with Private DNS Resolver, Private Link zones, optional firewall and Bastion, governed spokes and platform logging.

**Level:** Advanced · **Resources declared:** 48 · **Provider:** azure

## What it builds

A connectivity resource group with a hub network (firewall, Bastion, DNS resolver inbound and outbound, and shared subnets), an Azure DNS Private Resolver with a forwarding ruleset for on-premises domains, and Private DNS zones for Blob, Key Vault, SQL, ACR and Service Bus private endpoints. Each spoke gets its own resource group, network, workload and endpoint subnets, an NSG, two-way peering with the hub, the hub resolver as its DNS server, and policy assignments for allowed locations, no public IPs on NICs and NSGs on subnets. Azure Firewall with a policy and IP groups, route tables that send spoke traffic through it, and Azure Bastion are optional. Subscription activity, firewall and network metrics go to one Log Analytics workspace, with alerts on route and peering changes.

## Why this level

Advanced: a platform for many teams, spanning three networks, DNS for hybrid and Private Link, optional inspection, governance and central logging. It declares 48 resources.

## Well-Architected considerations

Security: no public IPs in spokes, deny-by-default NSGs, optional central firewall with threat intelligence. Reliability: zone-redundant firewall and a managed resolver. Operational excellence: one place for DNS, one workspace for logs, alerts on network changes.

## Cost and cleanup

With the firewall and Bastion off, the main costs are the two resolver endpoints and log ingestion. Azure Firewall Standard costs about $900 a month plus data; Bastion Standard about $210 a month.

## Prerequisites and permissions

Owner (or Contributor plus Resource Policy Contributor and Monitoring Contributor) on the subscription. Point on-premises conditional forwarders at the dns_resolver_inbound_ip output once VPN or ExpressRoute is connected.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Azure DNS Private Resolver](https://learn.microsoft.com/en-us/azure/dns/dns-private-resolver-overview) · [Hub-spoke network topology](https://learn.microsoft.com/en-us/azure/architecture/networking/architecture/hub-spoke) · [Private endpoint DNS](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-dns)
