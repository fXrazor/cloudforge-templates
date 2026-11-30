# AWS Transit Gateway Hub with Central Endpoints

A transit gateway connecting isolated spoke VPCs to shared VPC endpoints and one egress VPC, with flow logs and RAM sharing.

**Level:** Advanced · **Resources declared:** 55 · **Provider:** aws

## What it builds

A transit gateway with separate spoke and platform route tables; a shared services VPC with interface endpoints for the services you choose, an endpoint security group, and a Route 53 private hosted zone per service associated with every VPC, so normal service names resolve to the central endpoints; an egress VPC with an internet gateway, a NAT gateway and return routes; spoke VPCs with private and attachment subnets in two AZs and a default route to the transit gateway; associations and propagations so spokes reach shared services and the internet but not each other; a RAM share for other accounts; and KMS-encrypted flow logs for every VPC and the transit gateway, with an alarm on packets dropped for lack of a route.

## Why this level

Advanced: a multi-VPC network platform with routing domains, central endpoints, central egress, cross-account sharing and network logging. It declares 55 resources.

## Well-Architected considerations

Security: spokes are isolated from each other and have no internet gateways. Cost optimisation: one set of endpoints and one NAT gateway serve every VPC. Operational excellence: one place to add VPCs, flow logs everywhere. Reliability: endpoints and attachments span two AZs (add a second NAT gateway for full AZ independence).

## Cost and cleanup

Each transit gateway attachment bills hourly plus per GB processed. Interface endpoints bill per AZ per hour. The NAT gateway bills hourly plus per GB.

## Prerequisites and permissions

An AWS account with permission for EC2, Route 53, RAM, IAM and KMS. To share with your organisation, turn on RAM sharing with AWS Organizations in the management account first.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Centralised VPC endpoints](https://docs.aws.amazon.com/whitepapers/latest/building-scalable-secure-multi-vpc-network-infrastructure/centralized-access-to-vpc-private-endpoints.html) · [Centralised egress](https://docs.aws.amazon.com/whitepapers/latest/building-scalable-secure-multi-vpc-network-infrastructure/centralized-egress-to-internet.html) · [Transit gateway route tables](https://docs.aws.amazon.com/vpc/latest/tgw/tgw-route-tables.html)
