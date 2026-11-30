# AWS ECS Fargate Web Service

A containerised web service on Fargate in private subnets behind an HTTPS load balancer, with autoscaling and alarms.

**Level:** Intermediate · **Resources declared:** 29 · **Provider:** aws

## What it builds

A VPC across two availability zones with public and private subnets, an internet gateway and a NAT gateway; security groups that only let the load balancer reach the tasks; an Application Load Balancer with an HTTPS listener using your ACM certificate; an ECS cluster with Container Insights; a task definition with a read-only root filesystem and separate execution and task roles; a service with deployment circuit breaker and rollback; CPU target-tracking autoscaling; a CloudWatch log group; and an alarm on unhealthy targets.

## Why this level

Intermediate: a full web workload (network, load balancing, compute, scaling, monitoring) with 29 resources.

## Well-Architected considerations

Reliability: two zones, health checks, circuit breaker with automatic rollback. Security: tasks have no public IPs, TLS 1.2+ at the load balancer, least-privilege roles. Performance: target-tracking autoscaling.

## Cost and cleanup

The NAT gateway and load balancer bill hourly whether or not there is traffic. Fargate bills per second for running tasks.

## Prerequisites and permissions

An AWS account, an issued ACM certificate in the same Region, and a DNS record pointing your domain at the load balancer DNS name output.

## Values you need

The wizard asks for these because they have no safe default:

- **ACM certificate ARN** (`certificate_arn`). The HTTPS listener needs a certificate for your domain, and only you can prove you own it. Request or import a certificate in AWS Certificate Manager in the same Region and wait for status Issued. Console: Certificate Manager, open the certificate, copy ARN. CLI: aws acm list-certificates --region <region> --certificate-statuses ISSUED

Every other field is optional and starts with a default that works.

## Source

[Amazon ECS on Fargate](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/AWS_Fargate.html) · [Service auto scaling](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/service-auto-scaling.html)
