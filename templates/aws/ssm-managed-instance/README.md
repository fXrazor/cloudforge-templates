# AWS EC2 with Session Manager

An encrypted Amazon Linux instance you reach through Session Manager, with no SSH keys and no inbound ports.

**Level:** Basic · **Resources declared:** 10 · **Provider:** aws

## What it builds

A VPC with one public subnet, an internet gateway and route table, a security group with no inbound rules, an IAM role with the AmazonSSMManagedInstanceCore policy, and an Amazon Linux 2023 instance with IMDSv2 required and an encrypted gp3 root volume.

## Why this level

Basic: one concept (reach a server safely without SSH) in one VPC, with ten resources.

## Well-Architected considerations

Security: no open ports, no key pairs, IMDSv2 only, encrypted disk, every session logged by Systems Manager. Operational excellence: patch and run commands through Systems Manager.

## Cost and cleanup

The instance and its volume bill while they exist; stop the instance to pause compute charges. A public IPv4 address also bills hourly.

## Prerequisites and permissions

An AWS account and the Session Manager plugin for the AWS CLI. Connect with aws ssm start-session --target <instance_id>.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html) · [IMDSv2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-service.html)
