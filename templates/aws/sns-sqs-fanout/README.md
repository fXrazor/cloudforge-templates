# AWS SNS to SQS Fan-out

One SNS topic that copies each message to several encrypted SQS queues, each with its own dead-letter queue.

**Level:** Basic · **Resources declared:** 6 · **Provider:** aws

## What it builds

A KMS key whose policy lets SNS encrypt for the queues, an encrypted SNS topic, and for each subscriber an encrypted SQS queue, a dead-letter queue with 14-day retention, a queue policy that only accepts messages from the topic, and a raw-delivery subscription.

## Why this level

Basic: one concept (decouple producers from several consumers). It declares seven resources; the per-subscriber blocks repeat with for_each.

## Well-Architected considerations

Reliability: retries and dead-letter queues isolate failures per consumer. Security: encryption at rest with your key and queue policies scoped to the topic. Performance: consumers scale independently.

## Cost and cleanup

SNS and SQS bill per million requests; the KMS key is about $1 a month plus requests.

## Prerequisites and permissions

An AWS account with permission to create KMS keys, SNS topics and SQS queues.

## Values you need

Nothing is required. Every field starts with a default that works, so you can create this template as it is and change values later in terraform.tfvars.

## Source

[Fan-out to SQS queues](https://docs.aws.amazon.com/sns/latest/dg/sns-sqs-as-subscriber.html) · [SQS dead-letter queues](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html)
