# Azure WAF Ingress Hub for Private Web Apps

One zone-redundant Application Gateway WAF in a hub network publishing private App Service apps in peered spokes over HTTPS.

**Level:** Advanced · **Resources declared:** 45 · **Provider:** azure

## What it builds

A hub resource group and network with an Application Gateway subnet and NSG (web traffic, Gateway Manager and load balancer probes allowed); a Key Vault with a self-signed wildcard certificate that renews itself; a user-assigned identity the gateway uses to read it; a WAF policy with OWASP 3.2 and bot protection, a per-client rate limit and optional country blocking; and a zone-redundant WAF_v2 Application Gateway with HTTP to HTTPS redirects and one HTTPS listener, probe and backend per site. Each site gets a resource group, a spoke network peered to the hub, a delegated integration subnet, an endpoint subnet whose NSG only admits the gateway, a zone-balanced App Service plan, a Linux web app with public access off, and a private endpoint registered in a shared privatelink.azurewebsites.net zone. Gateway access and firewall logs, app logs and vault audit logs go to one workspace, with policies requiring WAF, HTTPS-only and private apps, and alerts for unhealthy backends, failed requests and WAF policy changes.

## Why this level

Advanced: a shared ingress platform across a hub and several spokes, with inspection, private networking, certificate management and governance. It declares 45 resources.

## Well-Architected considerations

Security: a single WAF in front of every site, apps unreachable except through it, TLS 1.2+ with a modern policy. Reliability: zone-redundant gateway and zone-balanced plans, health probes per site. Operational excellence: certificates renew automatically and every request is logged.

## Cost and cleanup

Application Gateway WAF_v2 has a fixed hourly charge plus capacity units. Each site adds a Premium v3 plan with three instances. Log Analytics bills per GB.

## Prerequisites and permissions

Owner (or Contributor plus User Access Administrator) on the subscription. To use a real certificate, import it into the vault under the same name; the gateway picks up the new version. Restrict the vault's network rules after the first apply.

## Values you need

The wizard asks for these because they have no safe default:

- **Your DNS domain** (`domain`). The gateway needs the host names your users will type and a certificate for them, and only you know which domain that is. A domain where you can create DNS records. After creating, add an A record per site pointing at the gateway_public_ip output (or a CNAME to gateway_fqdn).

Every other field is optional and starts with a default that works.

## Source

[Application Gateway WAF](https://learn.microsoft.com/en-us/azure/web-application-firewall/ag/ag-overview) · [App Service private endpoints](https://learn.microsoft.com/en-us/azure/app-service/overview-private-endpoint) · [Key Vault certificates for Application Gateway](https://learn.microsoft.com/en-us/azure/application-gateway/key-vault-certs)
