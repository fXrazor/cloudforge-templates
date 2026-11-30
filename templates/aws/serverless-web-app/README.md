# AWS Serverless Web App

A static site on CloudFront and S3 with a Cognito-protected HTTP API, Lambda and DynamoDB.

**Level:** Intermediate · **Resources declared:** 23 · **Provider:** aws

## What it builds

A private, encrypted, versioned S3 bucket served through CloudFront with origin access control and a security headers policy; a Cognito user pool and web client; an HTTP API with a JWT authorizer, access logging and a route to a Lambda function; the function's role scoped to one DynamoDB table; and an on-demand DynamoDB table with point-in-time recovery.

## Why this level

Intermediate: a complete three-tier serverless application with authentication, 23 resources and no servers.

## Well-Architected considerations

Security: private bucket, authenticated API, HTTPS only, security headers, least-privilege function role. Reliability: managed services across zones and point-in-time recovery. Cost optimisation: everything bills per request.

## Cost and cleanup

Costs follow usage. CloudFront, Lambda, API Gateway, DynamoDB and Cognito all have free tiers that cover a small app.

## Prerequisites and permissions

An AWS account. Upload your site with aws s3 sync ./dist s3://<bucket> and replace the sample function code with your own.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique site bucket name** (`site_bucket_name`). S3 bucket names are shared by every AWS account in the world, so CloudForge cannot pick one that is guaranteed to be free. Use 3-63 lowercase letters, digits, dots or hyphens. Adding your account ID or a random suffix makes a clash unlikely. Check: aws s3api head-bucket --bucket <name> (a 404 means it is free).

Every other field is optional and starts with a default that works.

## Source

[CloudFront origin access control](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) · [HTTP API JWT authorizers](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-jwt-authorizer.html)
