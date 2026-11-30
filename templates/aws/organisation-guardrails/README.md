# AWS Organisation Guardrails and Backup

Organisational units, service control, backup and tag policies, an organisation CloudTrail, central and DR backup vaults and security alerts.

**Level:** Advanced · **Resources declared:** 50 · **Provider:** aws

## What it builds

Security, Infrastructure, Workloads and Sandbox OUs; service control policies that stop accounts leaving the organisation or turning off CloudTrail, GuardDuty, Config and Security Hub, block the root user, restrict Regions, protect backups and limit sandboxes; a backup policy that backs up tagged resources daily and copies them to locked central and DR vaults; a tag policy; cross-account backup turned on; an organisation-wide, multi-Region CloudTrail with log file validation into a private, versioned, KMS-encrypted bucket with lifecycle rules and into CloudWatch Logs; an organisation Access Analyzer; and EventBridge rules in us-east-1 that email root sign-ins and organisation changes.

## Why this level

Advanced: organisation-wide governance across every account, combining preventive policy, backup, audit and alerting. It declares 50 resources.

## Well-Architected considerations

Security: preventive controls no member account can override, tamper-evident audit logs, protected backups. Reliability: daily backups copied to a second Region with vault lock. Operational excellence: one trail and one alert topic for the whole organisation.

## Cost and cleanup

Organizations, SCPs, backup and tag policies are free. CloudTrail management events for the first trail are free; S3, CloudWatch Logs, KMS and backup storage bill by usage.

## Prerequisites and permissions

Run in the AWS Organizations management account with all features on, and enable the SCP, backup and tag policy types first (aws organizations enable-policy-type). Member accounts need the AWSBackupDefaultServiceRole (created the first time someone uses AWS Backup in the account, or by StackSets). Test SCPs on the Sandbox OU before attaching them to Workloads.

## Values you need

The wizard asks for these because they have no safe default:

- **Globally unique trail bucket name** (`trail_bucket_name`). S3 bucket names are shared by every AWS account in the world, so CloudForge cannot pick one that is guaranteed to be free. Use 3-63 lowercase letters, digits, dots or hyphens. Adding your account ID or a random suffix makes a clash unlikely. Check: aws s3api head-bucket --bucket <name> (a 404 means it is free).

Every other field is optional and starts with a default that works.

## Source

[Service control policies](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_scps.html) · [Backup policies](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_backup.html) · [Organisation trails](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/creating-trail-organization.html)
