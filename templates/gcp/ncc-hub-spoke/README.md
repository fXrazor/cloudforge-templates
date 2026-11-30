# Google Cloud NCC Star Topology

A Network Connectivity Center star with shared services at the centre, workload VPCs at the edge, one network firewall policy and central network logs.

**Level:** Advanced · **Resources declared:** 40 · **Provider:** gcp

## What it builds

A shared services VPC and workload VPCs with flow-logged subnets, Cloud Router and Cloud NAT each, and DNS query logging; a Network Connectivity Center hub in star topology with the shared VPC in the centre group and workloads in the edge group; per-workload secure tag keys with web and db values; one global network firewall policy associated with every VPC (IAP, health checks, shared-to-workload, workload-to-shared, web-to-db by tag, same-workload HTTPS, deny malicious egress by threat intelligence, deny everything else); a private DNS zone with peering zones; a Private Service Connect endpoint for Google APIs exported through the hub; a project policy blocking external VM IPs; optional admin groups; a network log bucket with a sink, firewall log view, denied-connections metric, alert and dashboard; and optional test VMs.

## Why this level

Advanced: a multi-VPC network platform with hub routing, tag-based firewall policy, private API access and network logging. It declares 40 resources.

## Well-Architected considerations

Security: workloads are isolated from each other, one firewall policy is the single source of truth, everything denied is logged. Operational excellence: add a VPC by adding one map entry. Performance: global routing and Private Service Connect keep Google API traffic on Google's network.

## Cost and cleanup

NCC bills per spoke-hour and per GB between spokes. Cloud NAT bills per gateway-hour and per GB. Flow and firewall logs bill by volume beyond the free tier.

## Prerequisites and permissions

Owner (or Network Admin, Security Admin, Tag Admin and Logging Admin) on the host project, with billing on. Bind the secure tags to VMs with gcloud resource-manager tags bindings create.

## Values you need

The wizard asks for these because they have no safe default:

- **Google Cloud project ID** (`project_id`). Every Google Cloud resource belongs to a project, and only you know which one to use. Console: the project picker at the top shows the ID column (not the name or number). CLI: gcloud projects list, or gcloud config get-value project for the current one. The wizard does not store it: after creating, set project_id in terraform.tfvars (or TF_VAR_project_id) before you plan.

Every other field is optional and starts with a default that works.

Cloud account IDs (`project_id`) are never stored in a template or written by the wizard. Set them in terraform.tfvars, or as TF_VAR_ environment variables, before you plan.

## Source

[NCC VPC spokes](https://cloud.google.com/network-connectivity/docs/network-connectivity-center/concepts/vpc-spokes-overview) · [Star topology](https://cloud.google.com/network-connectivity/docs/network-connectivity-center/concepts/star-topology) · [Network firewall policies](https://cloud.google.com/firewall/docs/network-firewall-policies)
