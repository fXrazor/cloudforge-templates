provider "aws" {
  region = var.region

  default_tags {
    tags = { Platform = "organisation-guardrails", ManagedBy = "cloudforge" }
  }
}

provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = { Platform = "organisation-guardrails", ManagedBy = "cloudforge" }
  }
}

# Console sign-in and Organizations API events are delivered in us-east-1, so the alert rules live there.
provider "aws" {
  alias  = "global"
  region = "us-east-1"

  default_tags {
    tags = { Platform = "organisation-guardrails", ManagedBy = "cloudforge" }
  }
}

data "aws_organizations_organization" "current" {}
data "aws_caller_identity" "current" {}

locals {
  root_id  = data.aws_organizations_organization.current.roots[0].id
  org_id   = data.aws_organizations_organization.current.id
  account  = data.aws_caller_identity.current.account_id
  vault    = "${var.prefix}-central"
  log_name = "/${var.prefix}/organisation-trail"
}

# ---------------------------------------------------------------- Organisational units

resource "aws_organizations_organizational_unit" "security" {
  name      = "Security"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "infrastructure" {
  name      = "Infrastructure"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "workloads" {
  name      = "Workloads"
  parent_id = local.root_id
}

resource "aws_organizations_organizational_unit" "sandbox" {
  name      = "Sandbox"
  parent_id = local.root_id
}

# ---------------------------------------------------------------- Service control policies

resource "aws_organizations_policy" "protect_organisation" {
  name        = "${var.prefix}-protect-organisation"
  description = "Accounts cannot leave the organisation or switch off its security services."
  type        = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "NoLeaving", Effect = "Deny", Action = "organizations:LeaveOrganization", Resource = "*" },
      {
        Sid    = "KeepAuditOn"
        Effect = "Deny"
        Action = [
          "cloudtrail:StopLogging", "cloudtrail:DeleteTrail", "cloudtrail:UpdateTrail",
          "guardduty:DeleteDetector", "guardduty:DisassociateFromMasterAccount", "guardduty:UpdateDetector",
          "config:StopConfigurationRecorder", "config:DeleteConfigurationRecorder", "config:DeleteDeliveryChannel",
          "access-analyzer:DeleteAnalyzer", "securityhub:DisableSecurityHub",
        ]
        Resource = "*"
      },
    ]
  })
}

resource "aws_organizations_policy" "deny_root_user" {
  name        = "${var.prefix}-deny-root-user"
  description = "The root user of member accounts cannot be used."
  type        = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "NoRoot"
      Effect    = "Deny"
      Action    = "*"
      Resource  = "*"
      Condition = { StringLike = { "aws:PrincipalArn" = "arn:aws:iam::*:root" } }
    }]
  })
}

resource "aws_organizations_policy" "allowed_regions" {
  name        = "${var.prefix}-allowed-regions"
  description = "Regional services can only be used in the allowed Regions."
  type        = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "DenyOtherRegions"
      Effect = "Deny"
      NotAction = [
        "iam:*", "organizations:*", "account:*", "sts:*", "support:*", "trustedadvisor:*", "health:*",
        "route53:*", "route53domains:*", "cloudfront:*", "waf:*", "wafv2:*", "shield:*", "globalaccelerator:*",
        "budgets:*", "ce:*", "cur:*", "pricing:*", "kms:*", "s3:GetBucketLocation", "s3:ListAllMyBuckets",
        "sso:*", "identitystore:*", "ec2:DescribeRegions", "acm:*", "networkmanager:*",
      ]
      Resource  = "*"
      Condition = { StringNotEquals = { "aws:RequestedRegion" = var.allowed_regions } }
    }]
  })
}

resource "aws_organizations_policy" "protect_backups" {
  name        = "${var.prefix}-protect-backups"
  description = "Backup vaults, plans and recovery points cannot be deleted or changed by member accounts."
  type        = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "KeepBackups"
      Effect = "Deny"
      Action = [
        "backup:DeleteBackupVault", "backup:DeleteBackupVaultAccessPolicy", "backup:DeleteRecoveryPoint",
        "backup:PutBackupVaultAccessPolicy", "backup:DeleteBackupVaultLockConfiguration", "backup:UpdateRecoveryPointLifecycle",
      ]
      Resource  = "*"
      Condition = { ArnNotLike = { "aws:PrincipalArn" = "arn:aws:iam::*:role/OrganizationAccountAccessRole" } }
    }]
  })
}

resource "aws_organizations_policy" "sandbox_limits" {
  name        = "${var.prefix}-sandbox-limits"
  description = "Sandbox accounts cannot create networks that connect elsewhere or buy reserved capacity."
  type        = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "NoConnectivityOrCommitments"
      Effect = "Deny"
      Action = [
        "ec2:CreateVpnGateway", "ec2:CreateTransitGatewayVpcAttachment", "ec2:AcceptVpcPeeringConnection",
        "ec2:CreateVpcPeeringConnection", "directconnect:*", "ec2:PurchaseReservedInstancesOffering",
        "savingsplans:CreateSavingsPlan", "rds:PurchaseReservedDBInstancesOffering",
      ]
      Resource = "*"
    }]
  })
}

resource "aws_organizations_policy_attachment" "protect_organisation" {
  policy_id = aws_organizations_policy.protect_organisation.id
  target_id = local.root_id
}

resource "aws_organizations_policy_attachment" "deny_root_workloads" {
  policy_id = aws_organizations_policy.deny_root_user.id
  target_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_policy_attachment" "deny_root_sandbox" {
  policy_id = aws_organizations_policy.deny_root_user.id
  target_id = aws_organizations_organizational_unit.sandbox.id
}

resource "aws_organizations_policy_attachment" "allowed_regions" {
  policy_id = aws_organizations_policy.allowed_regions.id
  target_id = local.root_id
}

resource "aws_organizations_policy_attachment" "protect_backups" {
  policy_id = aws_organizations_policy.protect_backups.id
  target_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_policy_attachment" "sandbox_limits" {
  policy_id = aws_organizations_policy.sandbox_limits.id
  target_id = aws_organizations_organizational_unit.sandbox.id
}

# ---------------------------------------------------------------- Backup policy

resource "aws_organizations_policy" "backup" {
  name        = "${var.prefix}-daily-backup"
  description = "Daily backups of tagged resources, copied to a central vault and a second Region."
  type        = "BACKUP_POLICY"
  content = jsonencode({
    plans = {
      "${var.prefix}-daily" = {
        regions = { "@@assign" = var.allowed_regions }
        rules = {
          daily = {
            schedule_expression            = { "@@assign" = "cron(0 3 ? * * *)" }
            start_backup_window_minutes    = { "@@assign" = "60" }
            complete_backup_window_minutes = { "@@assign" = "720" }
            target_backup_vault_name       = { "@@assign" = "Default" }
            lifecycle                      = { delete_after_days = { "@@assign" = tostring(var.backup_retention_days) } }
            copy_actions = {
              (aws_backup_vault.central.arn) = {
                target_backup_vault_arn = { "@@assign" = aws_backup_vault.central.arn }
                lifecycle               = { delete_after_days = { "@@assign" = tostring(var.copy_retention_days) } }
              }
              (aws_backup_vault.dr.arn) = {
                target_backup_vault_arn = { "@@assign" = aws_backup_vault.dr.arn }
                lifecycle               = { delete_after_days = { "@@assign" = tostring(var.copy_retention_days) } }
              }
            }
          }
        }
        selections = {
          tags = {
            tagged = {
              iam_role_arn = { "@@assign" = "arn:aws:iam::$account:role/service-role/AWSBackupDefaultServiceRole" }
              tag_key      = { "@@assign" = "backup" }
              tag_value    = { "@@assign" = [var.backup_tag_value] }
            }
          }
        }
      }
    }
  })
}

resource "aws_organizations_policy_attachment" "backup" {
  policy_id = aws_organizations_policy.backup.id
  target_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_policy" "tags" {
  name        = "${var.prefix}-tag-keys"
  description = "Standard spelling for the organisation's tag keys."
  type        = "TAG_POLICY"
  content = jsonencode({
    tags = { for k in var.required_tags : k => { tag_key = { "@@assign" = k } } }
  })
}

resource "aws_organizations_policy_attachment" "tags" {
  policy_id = aws_organizations_policy.tags.id
  target_id = local.root_id
}

resource "aws_backup_global_settings" "cross_account" {
  global_settings = {
    isCrossAccountBackupEnabled = "true"
  }
}

# ---------------------------------------------------------------- Central and DR vaults

resource "aws_kms_key" "backup" {
  description         = "${var.prefix} central backup vault"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "AccountAdmin", Effect = "Allow", Principal = { AWS = "arn:aws:iam::${local.account}:root" }, Action = "kms:*", Resource = "*" },
      {
        Sid       = "OrganisationCopies"
        Effect    = "Allow"
        Principal = { AWS = "*" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey", "kms:CreateGrant"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:PrincipalOrgID" = local.org_id } }
      },
    ]
  })
}

resource "aws_kms_alias" "backup" {
  name          = "alias/${var.prefix}-backup"
  target_key_id = aws_kms_key.backup.key_id
}

resource "aws_backup_vault" "central" {
  name        = local.vault
  kms_key_arn = aws_kms_key.backup.arn
}

resource "aws_backup_vault_policy" "central" {
  backup_vault_name = aws_backup_vault.central.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "OrganisationCanCopyIn"
      Effect    = "Allow"
      Principal = { AWS = "*" }
      Action    = "backup:CopyIntoBackupVault"
      Resource  = "*"
      Condition = { StringEquals = { "aws:PrincipalOrgID" = local.org_id } }
    }]
  })
}

# Governance mode: recovery points cannot be deleted early except by specially permitted roles.
resource "aws_backup_vault_lock_configuration" "central" {
  backup_vault_name  = aws_backup_vault.central.name
  min_retention_days = 7
  max_retention_days = 365
}

resource "aws_kms_key" "backup_dr" {
  provider            = aws.dr
  description         = "${var.prefix} DR backup vault"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "AccountAdmin", Effect = "Allow", Principal = { AWS = "arn:aws:iam::${local.account}:root" }, Action = "kms:*", Resource = "*" },
      {
        Sid       = "OrganisationCopies"
        Effect    = "Allow"
        Principal = { AWS = "*" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey", "kms:CreateGrant"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:PrincipalOrgID" = local.org_id } }
      },
    ]
  })
}

resource "aws_backup_vault" "dr" {
  provider    = aws.dr
  name        = "${local.vault}-dr"
  kms_key_arn = aws_kms_key.backup_dr.arn
}

resource "aws_backup_vault_policy" "dr" {
  provider          = aws.dr
  backup_vault_name = aws_backup_vault.dr.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "OrganisationCanCopyIn"
      Effect    = "Allow"
      Principal = { AWS = "*" }
      Action    = "backup:CopyIntoBackupVault"
      Resource  = "*"
      Condition = { StringEquals = { "aws:PrincipalOrgID" = local.org_id } }
    }]
  })
}

resource "aws_backup_vault_lock_configuration" "dr" {
  provider           = aws.dr
  backup_vault_name  = aws_backup_vault.dr.name
  min_retention_days = 7
  max_retention_days = 365
}

# ---------------------------------------------------------------- Organisation trail

resource "aws_kms_key" "trail" {
  description         = "${var.prefix} organisation CloudTrail"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "AccountAdmin", Effect = "Allow", Principal = { AWS = "arn:aws:iam::${local.account}:root" }, Action = "kms:*", Resource = "*" },
      {
        Sid       = "CloudTrailEncrypt"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = ["kms:GenerateDataKey*", "kms:DescribeKey"]
        Resource  = "*"
        Condition = { StringLike = { "kms:EncryptionContext:aws:cloudtrail:arn" = "arn:aws:cloudtrail:*:${local.account}:trail/*" } }
      },
      {
        Sid       = "CloudWatchLogs"
        Effect    = "Allow"
        Principal = { Service = "logs.${var.region}.amazonaws.com" }
        Action    = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
        Resource  = "*"
        Condition = { ArnLike = { "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${var.region}:${local.account}:log-group:${local.log_name}" } }
      },
      {
        Sid       = "SecurityTeamReads"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.account}:root" }
        Action    = ["kms:Decrypt", "kms:ReEncryptFrom"]
        Resource  = "*"
        Condition = { StringLike = { "kms:EncryptionContext:aws:cloudtrail:arn" = "arn:aws:cloudtrail:*:${local.account}:trail/*" } }
      },
    ]
  })
}

resource "aws_kms_alias" "trail" {
  name          = "alias/${var.prefix}-organisation-trail"
  target_key_id = aws_kms_key.trail.key_id
}

resource "aws_s3_bucket" "trail" {
  bucket = var.trail_bucket_name
}

resource "aws_s3_bucket_ownership_controls" "trail" {
  bucket = aws_s3_bucket.trail.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "trail" {
  bucket                  = aws_s3_bucket.trail.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "trail" {
  bucket = aws_s3_bucket.trail.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "trail" {
  bucket = aws_s3_bucket.trail.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.trail.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "trail" {
  bucket = aws_s3_bucket.trail.id

  rule {
    id     = "archive-then-expire"
    status = "Enabled"
    filter {}

    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }
    expiration {
      days = 2555
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}

resource "aws_s3_bucket_policy" "trail" {
  bucket = aws_s3_bucket.trail.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "TrailAclCheck"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = aws_s3_bucket.trail.arn
        Condition = { StringEquals = { "aws:SourceArn" = "arn:aws:cloudtrail:${var.region}:${local.account}:trail/${var.prefix}-organisation" } }
      },
      {
        Sid       = "TrailWrite"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = ["${aws_s3_bucket.trail.arn}/AWSLogs/${local.account}/*", "${aws_s3_bucket.trail.arn}/AWSLogs/${local.org_id}/*"]
        Condition = { StringEquals = { "aws:SourceArn" = "arn:aws:cloudtrail:${var.region}:${local.account}:trail/${var.prefix}-organisation" } }
      },
      {
        Sid       = "TlsOnly"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.trail.arn, "${aws_s3_bucket.trail.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
    ]
  })
  depends_on = [aws_s3_bucket_public_access_block.trail]
}

resource "aws_cloudwatch_log_group" "trail" {
  name              = local.log_name
  retention_in_days = var.trail_log_retention_days
  kms_key_id        = aws_kms_key.trail.arn
}

resource "aws_iam_role" "trail_logs" {
  name = "${var.prefix}-organisation-trail-logs"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "cloudtrail.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "trail_logs" {
  name = "write-trail-logs"
  role = aws_iam_role.trail_logs.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.trail.arn}:*" }]
  })
}

resource "aws_cloudtrail" "organisation" {
  name                          = "${var.prefix}-organisation"
  s3_bucket_name                = aws_s3_bucket.trail.id
  kms_key_id                    = aws_kms_key.trail.arn
  is_organization_trail         = true
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.trail.arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.trail_logs.arn
  depends_on                    = [aws_s3_bucket_policy.trail, aws_iam_role_policy.trail_logs]
}

resource "aws_accessanalyzer_analyzer" "organisation" {
  analyzer_name = "${var.prefix}-organisation"
  type          = "ORGANIZATION"
}

# ---------------------------------------------------------------- Alerts

# EventBridge cannot publish to a topic encrypted with the AWS-managed SNS key, so the topic uses its own.
resource "aws_kms_key" "alerts" {
  provider            = aws.global
  description         = "${var.prefix} security alert topic"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "AccountAdmin", Effect = "Allow", Principal = { AWS = "arn:aws:iam::${local.account}:root" }, Action = "kms:*", Resource = "*" },
      {
        Sid       = "EventBridgePublish"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceAccount" = local.account } }
      },
    ]
  })
}

resource "aws_kms_alias" "alerts" {
  provider      = aws.global
  name          = "alias/${var.prefix}-security-alerts"
  target_key_id = aws_kms_key.alerts.key_id
}

resource "aws_sns_topic" "security" {
  provider          = aws.global
  name              = "${var.prefix}-security-alerts"
  kms_master_key_id = aws_kms_key.alerts.arn
}

resource "aws_sns_topic_policy" "security" {
  provider = aws.global
  arn      = aws_sns_topic.security.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "EventBridgePublish"
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.security.arn
      Condition = { StringEquals = { "aws:SourceAccount" = local.account } }
    }]
  })
}

resource "aws_sns_topic_subscription" "security_email" {
  provider  = aws.global
  count     = var.security_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.security.arn
  protocol  = "email"
  endpoint  = var.security_email
}

resource "aws_cloudwatch_event_rule" "root_sign_in" {
  provider    = aws.global
  name        = "${var.prefix}-root-sign-in"
  description = "Someone signed in to an account as the root user."
  event_pattern = jsonencode({
    "detail-type" = ["AWS Console Sign In via CloudTrail"]
    detail        = { userIdentity = { type = ["Root"] } }
  })
}

resource "aws_cloudwatch_event_target" "root_sign_in" {
  provider = aws.global
  rule     = aws_cloudwatch_event_rule.root_sign_in.name
  arn      = aws_sns_topic.security.arn
}

resource "aws_cloudwatch_event_rule" "organisation_changes" {
  provider    = aws.global
  name        = "${var.prefix}-organisation-changes"
  description = "Policies, accounts or OUs in the organisation changed."
  event_pattern = jsonencode({
    source        = ["aws.organizations"]
    "detail-type" = ["AWS API Call via CloudTrail"]
    detail = { eventName = [
      "AttachPolicy", "DetachPolicy", "UpdatePolicy", "DeletePolicy", "CreateAccount", "RemoveAccountFromOrganization",
      "MoveAccount", "DeleteOrganizationalUnit", "DisablePolicyType",
    ] }
  })
}

resource "aws_cloudwatch_event_target" "organisation_changes" {
  provider = aws.global
  rule     = aws_cloudwatch_event_rule.organisation_changes.name
  arn      = aws_sns_topic.security.arn
}
