# AWS VPC Lattice Service Network

A VPC Lattice service network with IAM auth, Lambda services with canary routing, consumer VPCs, access logs and RAM sharing.

**Level:** Advanced · **Resources declared:** 53 · **Provider:** aws

## What it builds

A VPC Lattice service network with an IAM auth policy that only admits signed requests from your accounts; a services VPC the Lambda functions run in, with no route to the consumers; a Lambda-backed service per name, each with stable and canary aliases, Lattice target groups, an HTTPS listener with weighted routing, a header rule that forces the canary, its own auth policy and an errors alarm; consumer VPCs with subnets in two AZs, an association security group and a workload security group that can only reach Lattice; access logs and flow logs encrypted with your KMS key; a RAM share; and an optional Session Manager test client.

## Why this level

Advanced: an application network across several VPCs and accounts with zero-trust auth, progressive delivery, logging and sharing. It declares 53 resources.

## Well-Architected considerations

Security: every call is authenticated with IAM and checked twice (network and service policy); no peering or route tables to manage. Reliability: canary releases with instant rollback. Operational excellence: one access log for every service call.

## Cost and cleanup

Lattice bills per service per hour plus per GB and per million requests. Lambda and logs by usage. The test client and its endpoints add about $1.50 a day when On.

## Prerequisites and permissions

An AWS account with permission for VPC Lattice, Lambda, IAM, KMS and RAM. Callers sign requests with SigV4 (service vpc-lattice-svcs); the AWS SDKs and curl --aws-sigv4 can do this.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Amazon VPC Lattice](https://docs.aws.amazon.com/vpc-lattice/latest/ug/what-is-vpc-lattice.html) · [Lattice auth policies](https://docs.aws.amazon.com/vpc-lattice/latest/ug/auth-policies.html)
