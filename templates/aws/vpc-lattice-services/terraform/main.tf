provider "aws" {
  region = var.region

  default_tags {
    tags = { Platform = "service-network", ManagedBy = "cloudforge" }
  }
}

data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_ec2_managed_prefix_list" "lattice" {
  name = "com.amazonaws.${var.region}.vpc-lattice"
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

# Sample service code. Replace it with your own, or point source_file at your handler.
data "archive_file" "service" {
  type        = "zip"
  output_path = "${path.module}/.cloudforge-lattice-service.zip"

  source {
    filename = "handler.py"
    content  = <<-PY
      import json
      import os


      def handler(event, context):
          return {
              "statusCode": 200,
              "headers": {"content-type": "application/json"},
              "body": json.dumps({
                  "service": os.environ.get("SERVICE_NAME", "unknown"),
                  "version": os.environ.get("AWS_LAMBDA_FUNCTION_VERSION", "$LATEST"),
                  "path": event.get("path"),
              }),
          }
    PY
  }
}

locals {
  azs      = slice(data.aws_availability_zones.available.names, 0, 2)
  accounts = distinct(concat([data.aws_caller_identity.current.account_id], var.allowed_account_ids))
  subnets = { for pair in setproduct(keys(var.consumer_vpcs), [0, 1]) : "${pair[0]}-${pair[1]}" => {
    vpc   = pair[0]
    index = pair[1]
  } }
  first_vpc = sort(keys(var.consumer_vpcs))[0]
}

# ---------------------------------------------------------------- Service network

resource "aws_vpclattice_service_network" "main" {
  name      = "${var.prefix}-services"
  auth_type = "AWS_IAM"
}

# Only signed requests from your own accounts, arriving through an associated VPC, are allowed.
resource "aws_vpclattice_auth_policy" "network" {
  resource_identifier = aws_vpclattice_service_network.main.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = [for a in local.accounts : "arn:aws:iam::${a}:root"] }
      Action    = "vpc-lattice-svcs:Invoke"
      Resource  = "*"
      Condition = { StringNotEqualsIgnoreCase = { "aws:PrincipalType" = "anonymous" } }
    }]
  })
}

resource "aws_kms_key" "logs" {
  description         = "${var.prefix} service network logs"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdmin"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudWatchLogs"
        Effect    = "Allow"
        Principal = { Service = "logs.${var.region}.amazonaws.com" }
        Action    = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
        Resource  = "*"
        Condition = { ArnLike = { "kms:EncryptionContext:aws:logs:arn" = ["arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/${var.prefix}/*", "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${var.prefix}-*"] } }
      },
    ]
  })
}

resource "aws_kms_alias" "logs" {
  name          = "alias/${var.prefix}-service-network-logs"
  target_key_id = aws_kms_key.logs.key_id
}

resource "aws_cloudwatch_log_group" "access" {
  name              = "/${var.prefix}/vpc-lattice/access"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.logs.arn
}

resource "aws_vpclattice_access_log_subscription" "network" {
  resource_identifier = aws_vpclattice_service_network.main.arn
  destination_arn     = aws_cloudwatch_log_group.access.arn
}

# ---------------------------------------------------------------- Services (Lambda targets)

resource "aws_iam_role" "service" {
  name = "${var.prefix}-lattice-service"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "service_logs" {
  role       = aws_iam_role.service.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# The services run in their own VPC with no route to the consumers: VPC Lattice is the only way in.
resource "aws_vpc" "services" {
  cidr_block           = var.services_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-services" }
}

resource "aws_subnet" "services" {
  count             = 2
  vpc_id            = aws_vpc.services.id
  cidr_block        = cidrsubnet(var.services_cidr, 2, count.index)
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.prefix}-services-${local.azs[count.index]}" }
}

resource "aws_security_group" "services" {
  name        = "${var.prefix}-services"
  description = "Lambda services. No inbound rules; Lattice invokes them through the Lambda API."
  vpc_id      = aws_vpc.services.id
}

resource "aws_vpc_security_group_egress_rule" "services_https" {
  security_group_id = aws_security_group.services.id
  description       = "HTTPS inside the services VPC (add endpoints here for AWS APIs the code calls)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.services_cidr
}

resource "aws_cloudwatch_log_group" "service" {
  for_each          = toset(var.services)
  name              = "/aws/lambda/${var.prefix}-${each.value}"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.logs.arn
}

resource "aws_lambda_function" "service" {
  for_each         = toset(var.services)
  function_name    = "${var.prefix}-${each.value}"
  role             = aws_iam_role.service.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "handler.handler"
  filename         = data.archive_file.service.output_path
  source_code_hash = data.archive_file.service.output_base64sha256
  timeout          = 10
  memory_size      = 256
  publish          = true

  environment {
    variables = { SERVICE_NAME = each.value }
  }

  vpc_config {
    subnet_ids         = aws_subnet.services[*].id
    security_group_ids = [aws_security_group.services.id]
  }

  tracing_config {
    mode = "Active"
  }
  depends_on = [aws_cloudwatch_log_group.service, aws_iam_role_policy_attachment.service_logs]
}

resource "aws_lambda_alias" "stable" {
  for_each         = aws_lambda_function.service
  name             = "stable"
  function_name    = each.value.function_name
  function_version = each.value.version

  lifecycle {
    # Promote a new version by changing the alias, not by re-applying the template.
    ignore_changes = [function_version]
  }
}

resource "aws_lambda_alias" "canary" {
  for_each         = aws_lambda_function.service
  name             = "canary"
  function_name    = each.value.function_name
  function_version = each.value.version
}

resource "aws_lambda_permission" "stable" {
  for_each      = aws_lambda_alias.stable
  statement_id  = "AllowVpcLattice"
  action        = "lambda:InvokeFunction"
  function_name = each.value.function_name
  qualifier     = each.value.name
  principal     = "vpc-lattice.amazonaws.com"
  source_arn    = aws_vpclattice_target_group.stable[each.key].arn
}

resource "aws_lambda_permission" "canary" {
  for_each      = aws_lambda_alias.canary
  statement_id  = "AllowVpcLattice"
  action        = "lambda:InvokeFunction"
  function_name = each.value.function_name
  qualifier     = each.value.name
  principal     = "vpc-lattice.amazonaws.com"
  source_arn    = aws_vpclattice_target_group.canary[each.key].arn
}

resource "aws_vpclattice_target_group" "stable" {
  for_each = toset(var.services)
  name     = "${var.prefix}-${each.value}-stable"
  type     = "LAMBDA"

  config {
    lambda_event_structure_version = "V2"
  }
}

resource "aws_vpclattice_target_group" "canary" {
  for_each = toset(var.services)
  name     = "${var.prefix}-${each.value}-canary"
  type     = "LAMBDA"

  config {
    lambda_event_structure_version = "V2"
  }
}

resource "aws_vpclattice_target_group_attachment" "stable" {
  for_each                = aws_vpclattice_target_group.stable
  target_group_identifier = each.value.id

  target {
    id = aws_lambda_alias.stable[each.key].arn
  }
  depends_on = [aws_lambda_permission.stable]
}

resource "aws_vpclattice_target_group_attachment" "canary" {
  for_each                = aws_vpclattice_target_group.canary
  target_group_identifier = each.value.id

  target {
    id = aws_lambda_alias.canary[each.key].arn
  }
  depends_on = [aws_lambda_permission.canary]
}

resource "aws_vpclattice_service" "main" {
  for_each  = toset(var.services)
  name      = "${var.prefix}-${each.value}"
  auth_type = "AWS_IAM"
}

resource "aws_vpclattice_auth_policy" "service" {
  for_each            = aws_vpclattice_service.main
  resource_identifier = each.value.arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = [for a in local.accounts : "arn:aws:iam::${a}:root"] }
      Action    = "vpc-lattice-svcs:Invoke"
      Resource  = "${each.value.arn}/*"
    }]
  })
}

resource "aws_vpclattice_listener" "https" {
  for_each           = aws_vpclattice_service.main
  name               = "https"
  protocol           = "HTTPS"
  port               = 443
  service_identifier = each.value.id

  default_action {
    forward {
      target_groups {
        target_group_identifier = aws_vpclattice_target_group.stable[each.key].id
        weight                  = 100 - var.canary_percent
      }
      target_groups {
        target_group_identifier = aws_vpclattice_target_group.canary[each.key].id
        weight                  = var.canary_percent
      }
    }
  }
}

# Testers can force the canary with the header x-canary: true.
resource "aws_vpclattice_listener_rule" "force_canary" {
  for_each            = aws_vpclattice_listener.https
  name                = "force-canary"
  priority            = 10
  listener_identifier = each.value.listener_id
  service_identifier  = aws_vpclattice_service.main[each.key].id

  match {
    http_match {
      header_matches {
        name = "x-canary"
        match {
          exact = "true"
        }
      }
    }
  }

  action {
    forward {
      target_groups {
        target_group_identifier = aws_vpclattice_target_group.canary[each.key].id
        weight                  = 100
      }
    }
  }
}

resource "aws_vpclattice_service_network_service_association" "main" {
  for_each                   = aws_vpclattice_service.main
  service_identifier         = each.value.id
  service_network_identifier = aws_vpclattice_service_network.main.id
}

resource "aws_vpclattice_access_log_subscription" "service" {
  for_each            = aws_vpclattice_service.main
  resource_identifier = each.value.arn
  destination_arn     = aws_cloudwatch_log_group.access.arn
}

resource "aws_cloudwatch_metric_alarm" "service_errors" {
  for_each            = aws_lambda_function.service
  alarm_name          = "${var.prefix}-${each.key}-errors"
  alarm_description   = "The ${each.key} service is returning errors."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = each.value.function_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}

# ---------------------------------------------------------------- Consumer VPCs

resource "aws_vpc" "consumer" {
  for_each             = var.consumer_vpcs
  cidr_block           = each.value
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-${each.key}" }
}

resource "aws_subnet" "consumer" {
  for_each          = local.subnets
  vpc_id            = aws_vpc.consumer[each.value.vpc].id
  cidr_block        = cidrsubnet(var.consumer_vpcs[each.value.vpc], 4, each.value.index)
  availability_zone = local.azs[each.value.index]
  tags              = { Name = "${var.prefix}-${each.value.vpc}-${local.azs[each.value.index]}" }
}

resource "aws_security_group" "lattice" {
  for_each    = var.consumer_vpcs
  name        = "${var.prefix}-${each.key}-lattice"
  description = "Lets the VPC association accept HTTPS from inside the VPC."
  vpc_id      = aws_vpc.consumer[each.key].id
}

resource "aws_vpc_security_group_ingress_rule" "lattice_from_vpc" {
  for_each          = var.consumer_vpcs
  security_group_id = aws_security_group.lattice[each.key].id
  description       = "HTTPS from workloads in this VPC"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpclattice_service_network_vpc_association" "consumer" {
  for_each                   = var.consumer_vpcs
  vpc_identifier             = aws_vpc.consumer[each.key].id
  service_network_identifier = aws_vpclattice_service_network.main.id
  security_group_ids         = [aws_security_group.lattice[each.key].id]
}

resource "aws_security_group" "workload" {
  for_each    = var.consumer_vpcs
  name        = "${var.prefix}-${each.key}-workload"
  description = "Workloads that call services on the service network."
  vpc_id      = aws_vpc.consumer[each.key].id
}

resource "aws_vpc_security_group_egress_rule" "workload_to_lattice" {
  for_each          = var.consumer_vpcs
  security_group_id = aws_security_group.workload[each.key].id
  description       = "HTTPS to VPC Lattice"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = data.aws_ec2_managed_prefix_list.lattice.id
}

resource "aws_vpc_security_group_egress_rule" "workload_to_endpoints" {
  for_each          = var.consumer_vpcs
  security_group_id = aws_security_group.workload[each.key].id
  description       = "HTTPS to interface endpoints in this VPC"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

# ---------------------------------------------------------------- Flow logs

resource "aws_cloudwatch_log_group" "flow" {
  name              = "/${var.prefix}/vpc-flow-logs"
  retention_in_days = var.log_retention_days
  kms_key_id        = aws_kms_key.logs.arn
}

resource "aws_iam_role" "flow_logs" {
  name = "${var.prefix}-lattice-flow-logs"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id } }
    }]
  })
}

resource "aws_iam_role_policy" "flow_logs" {
  name = "write-flow-logs"
  role = aws_iam_role.flow_logs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
      Resource = "${aws_cloudwatch_log_group.flow.arn}:*"
    }]
  })
}

resource "aws_flow_log" "services" {
  vpc_id               = aws_vpc.services.id
  traffic_type         = "ALL"
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.flow.arn
  iam_role_arn         = aws_iam_role.flow_logs.arn
}

resource "aws_flow_log" "consumer" {
  for_each             = aws_vpc.consumer
  vpc_id               = each.value.id
  traffic_type         = "ALL"
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.flow.arn
  iam_role_arn         = aws_iam_role.flow_logs.arn
}

# ---------------------------------------------------------------- Sharing

resource "aws_ram_resource_share" "network" {
  name                      = "${var.prefix}-service-network"
  allow_external_principals = false
}

resource "aws_ram_resource_association" "network" {
  resource_arn       = aws_vpclattice_service_network.main.arn
  resource_share_arn = aws_ram_resource_share.network.arn
}

resource "aws_ram_principal_association" "network" {
  for_each           = toset(var.share_principals)
  principal          = each.value
  resource_share_arn = aws_ram_resource_share.network.arn
}

# ---------------------------------------------------------------- Optional test client

resource "aws_security_group" "endpoints" {
  count       = var.create_test_client ? 1 : 0
  name        = "${var.prefix}-${local.first_vpc}-ssm-endpoints"
  description = "Session Manager endpoints for the test client."
  vpc_id      = aws_vpc.consumer[local.first_vpc].id
}

resource "aws_vpc_security_group_ingress_rule" "endpoints" {
  count             = var.create_test_client ? 1 : 0
  security_group_id = aws_security_group.endpoints[0].id
  description       = "HTTPS from the VPC"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.consumer_vpcs[local.first_vpc]
}

resource "aws_vpc_endpoint" "ssm" {
  for_each            = var.create_test_client ? toset(["ssm", "ssmmessages", "ec2messages"]) : toset([])
  vpc_id              = aws_vpc.consumer[local.first_vpc].id
  service_name        = "com.amazonaws.${var.region}.${each.value}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [for k, s in aws_subnet.consumer : s.id if local.subnets[k].vpc == local.first_vpc]
  security_group_ids  = [aws_security_group.endpoints[0].id]
  private_dns_enabled = true
}

resource "aws_iam_role" "client" {
  count = var.create_test_client ? 1 : 0
  name  = "${var.prefix}-lattice-test-client"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "client_ssm" {
  count      = var.create_test_client ? 1 : 0
  role       = aws_iam_role.client[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "client_invoke" {
  count = var.create_test_client ? 1 : 0
  name  = "invoke-services"
  role  = aws_iam_role.client[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "vpc-lattice-svcs:Invoke"
      Resource = [for s in aws_vpclattice_service.main : "${s.arn}/*"]
    }]
  })
}

resource "aws_iam_instance_profile" "client" {
  count = var.create_test_client ? 1 : 0
  name  = "${var.prefix}-lattice-test-client"
  role  = aws_iam_role.client[0].name
}

resource "aws_instance" "client" {
  count                  = var.create_test_client ? 1 : 0
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t4g.nano"
  subnet_id              = aws_subnet.consumer["${local.first_vpc}-0"].id
  vpc_security_group_ids = [aws_security_group.workload[local.first_vpc].id]
  iam_instance_profile   = aws_iam_instance_profile.client[0].name

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
  }
  tags = { Name = "${var.prefix}-lattice-test-client" }
}
