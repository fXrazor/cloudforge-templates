provider "aws" {
  region = var.region

  default_tags {
    tags = { Platform = "network-hub", ManagedBy = "cloudforge" }
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
  spoke_subnets = { for pair in setproduct(keys(var.spokes), [0, 1]) : "${pair[0]}-${pair[1]}" => {
    spoke = pair[0]
    index = pair[1]
  } }
  vpc_ids = merge(
    { shared = aws_vpc.shared.id, egress = aws_vpc.egress.id },
    { for k, v in aws_vpc.spoke : k => v.id },
  )
}

# ---------------------------------------------------------------- Transit gateway

resource "aws_ec2_transit_gateway" "hub" {
  description                     = "${var.prefix} network hub"
  amazon_side_asn                 = 64512
  auto_accept_shared_attachments  = "disable"
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"
  dns_support                     = "enable"
  tags                            = { Name = "${var.prefix}-hub" }
}

# Spokes can reach shared services and the internet, but not each other.
resource "aws_ec2_transit_gateway_route_table" "spokes" {
  transit_gateway_id = aws_ec2_transit_gateway.hub.id
  tags               = { Name = "${var.prefix}-spokes" }
}

resource "aws_ec2_transit_gateway_route_table" "platform" {
  transit_gateway_id = aws_ec2_transit_gateway.hub.id
  tags               = { Name = "${var.prefix}-platform" }
}

# ---------------------------------------------------------------- Shared services VPC

resource "aws_vpc" "shared" {
  cidr_block           = var.shared_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-shared" }
}

resource "aws_subnet" "shared" {
  count             = 2
  vpc_id            = aws_vpc.shared.id
  cidr_block        = cidrsubnet(var.shared_cidr, 4, count.index)
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.prefix}-shared-${local.azs[count.index]}" }
}

resource "aws_subnet" "shared_tgw" {
  count             = 2
  vpc_id            = aws_vpc.shared.id
  cidr_block        = cidrsubnet(var.shared_cidr, 8, 255 - count.index)
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.prefix}-shared-tgw-${local.azs[count.index]}" }
}

resource "aws_route_table" "shared" {
  vpc_id = aws_vpc.shared.id
  tags   = { Name = "${var.prefix}-shared" }
}

resource "aws_route" "shared_default" {
  route_table_id         = aws_route_table.shared.id
  destination_cidr_block = "0.0.0.0/0"
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id
  depends_on             = [aws_ec2_transit_gateway_vpc_attachment.shared]
}

resource "aws_route_table_association" "shared" {
  count          = 2
  subnet_id      = aws_subnet.shared[count.index].id
  route_table_id = aws_route_table.shared.id
}

resource "aws_ec2_transit_gateway_vpc_attachment" "shared" {
  transit_gateway_id                              = aws_ec2_transit_gateway.hub.id
  vpc_id                                          = aws_vpc.shared.id
  subnet_ids                                      = aws_subnet.shared_tgw[*].id
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false
  tags                                            = { Name = "${var.prefix}-shared" }
}

resource "aws_ec2_transit_gateway_route_table_association" "shared" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.shared.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.platform.id
}

resource "aws_ec2_transit_gateway_route_table_propagation" "shared_to_spokes" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.shared.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.spokes.id
}

# ---------------------------------------------------------------- Central interface endpoints

resource "aws_security_group" "endpoints" {
  name        = "${var.prefix}-endpoints"
  description = "HTTPS to the central AWS service endpoints from every spoke."
  vpc_id      = aws_vpc.shared.id
  tags        = { Name = "${var.prefix}-endpoints" }
}

resource "aws_vpc_security_group_ingress_rule" "endpoints_from_spokes" {
  for_each          = var.spokes
  security_group_id = aws_security_group.endpoints.id
  description       = "HTTPS from the ${each.key} spoke"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_ingress_rule" "endpoints_from_shared" {
  security_group_id = aws_security_group.endpoints.id
  description       = "HTTPS from the shared services VPC"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.shared_cidr
}

resource "aws_vpc_endpoint" "service" {
  for_each            = toset(var.endpoint_services)
  vpc_id              = aws_vpc.shared.id
  service_name        = "com.amazonaws.${var.region}.${each.value}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.shared[*].id
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = false
  tags                = { Name = "${var.prefix}-${each.value}" }
}

# One private zone per service, shared by every VPC, so the normal service name resolves to the central endpoint.
resource "aws_route53_zone" "service" {
  for_each = toset(var.endpoint_services)
  name     = "${each.value}.${var.region}.amazonaws.com"
  comment  = "Central ${each.value} endpoint"

  vpc {
    vpc_id = aws_vpc.shared.id
  }

  dynamic "vpc" {
    for_each = aws_vpc.spoke
    content {
      vpc_id = vpc.value.id
    }
  }
}

resource "aws_route53_record" "service" {
  for_each = toset(var.endpoint_services)
  zone_id  = aws_route53_zone.service[each.value].zone_id
  name     = "${each.value}.${var.region}.amazonaws.com"
  type     = "A"

  alias {
    name                   = aws_vpc_endpoint.service[each.value].dns_entry[0].dns_name
    zone_id                = aws_vpc_endpoint.service[each.value].dns_entry[0].hosted_zone_id
    evaluate_target_health = true
  }
}

# ---------------------------------------------------------------- Egress VPC

resource "aws_vpc" "egress" {
  cidr_block           = var.egress_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-egress" }
}

resource "aws_internet_gateway" "egress" {
  vpc_id = aws_vpc.egress.id
  tags   = { Name = "${var.prefix}-egress" }
}

resource "aws_subnet" "egress_public" {
  count             = 2
  vpc_id            = aws_vpc.egress.id
  cidr_block        = cidrsubnet(var.egress_cidr, 2, count.index)
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.prefix}-egress-public-${local.azs[count.index]}" }
}

resource "aws_subnet" "egress_tgw" {
  count             = 2
  vpc_id            = aws_vpc.egress.id
  cidr_block        = cidrsubnet(var.egress_cidr, 6, 63 - count.index)
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.prefix}-egress-tgw-${local.azs[count.index]}" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.prefix}-egress-nat" }
}

resource "aws_nat_gateway" "egress" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.egress_public[0].id
  tags          = { Name = "${var.prefix}-egress" }
  depends_on    = [aws_internet_gateway.egress]
}

resource "aws_route_table" "egress_public" {
  vpc_id = aws_vpc.egress.id
  tags   = { Name = "${var.prefix}-egress-public" }
}

resource "aws_route" "egress_public_internet" {
  route_table_id         = aws_route_table.egress_public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.egress.id
}

# Return traffic for every private range goes back through the transit gateway.
resource "aws_route" "egress_public_return" {
  for_each               = merge(var.spokes, { shared = var.shared_cidr })
  route_table_id         = aws_route_table.egress_public.id
  destination_cidr_block = each.value
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id
  depends_on             = [aws_ec2_transit_gateway_vpc_attachment.egress]
}

resource "aws_route_table_association" "egress_public" {
  count          = 2
  subnet_id      = aws_subnet.egress_public[count.index].id
  route_table_id = aws_route_table.egress_public.id
}

resource "aws_route_table" "egress_tgw" {
  vpc_id = aws_vpc.egress.id
  tags   = { Name = "${var.prefix}-egress-tgw" }
}

resource "aws_route" "egress_tgw_nat" {
  route_table_id         = aws_route_table.egress_tgw.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.egress.id
}

resource "aws_route_table_association" "egress_tgw" {
  count          = 2
  subnet_id      = aws_subnet.egress_tgw[count.index].id
  route_table_id = aws_route_table.egress_tgw.id
}

resource "aws_ec2_transit_gateway_vpc_attachment" "egress" {
  transit_gateway_id                              = aws_ec2_transit_gateway.hub.id
  vpc_id                                          = aws_vpc.egress.id
  subnet_ids                                      = aws_subnet.egress_tgw[*].id
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false
  tags                                            = { Name = "${var.prefix}-egress" }
}

resource "aws_ec2_transit_gateway_route_table_association" "egress" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.egress.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.platform.id
}

resource "aws_ec2_transit_gateway_route" "spokes_default" {
  destination_cidr_block         = "0.0.0.0/0"
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.egress.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.spokes.id
}

resource "aws_ec2_transit_gateway_route" "platform_default" {
  destination_cidr_block         = "0.0.0.0/0"
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.egress.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.platform.id
}

# ---------------------------------------------------------------- Spoke VPCs

resource "aws_vpc" "spoke" {
  for_each             = var.spokes
  cidr_block           = each.value
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-${each.key}" }
}

resource "aws_subnet" "spoke" {
  for_each          = local.spoke_subnets
  vpc_id            = aws_vpc.spoke[each.value.spoke].id
  cidr_block        = cidrsubnet(var.spokes[each.value.spoke], 8, each.value.index)
  availability_zone = local.azs[each.value.index]
  tags              = { Name = "${var.prefix}-${each.value.spoke}-private-${local.azs[each.value.index]}" }
}

resource "aws_subnet" "spoke_tgw" {
  for_each          = local.spoke_subnets
  vpc_id            = aws_vpc.spoke[each.value.spoke].id
  cidr_block        = cidrsubnet(var.spokes[each.value.spoke], 12, 4095 - each.value.index)
  availability_zone = local.azs[each.value.index]
  tags              = { Name = "${var.prefix}-${each.value.spoke}-tgw-${local.azs[each.value.index]}" }
}

resource "aws_route_table" "spoke" {
  for_each = var.spokes
  vpc_id   = aws_vpc.spoke[each.key].id
  tags     = { Name = "${var.prefix}-${each.key}" }
}

resource "aws_route" "spoke_default" {
  for_each               = var.spokes
  route_table_id         = aws_route_table.spoke[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  transit_gateway_id     = aws_ec2_transit_gateway.hub.id
  depends_on             = [aws_ec2_transit_gateway_vpc_attachment.spoke]
}

resource "aws_route_table_association" "spoke" {
  for_each       = local.spoke_subnets
  subnet_id      = aws_subnet.spoke[each.key].id
  route_table_id = aws_route_table.spoke[each.value.spoke].id
}

resource "aws_ec2_transit_gateway_vpc_attachment" "spoke" {
  for_each                                        = var.spokes
  transit_gateway_id                              = aws_ec2_transit_gateway.hub.id
  vpc_id                                          = aws_vpc.spoke[each.key].id
  subnet_ids                                      = [for k, s in aws_subnet.spoke_tgw : s.id if local.spoke_subnets[k].spoke == each.key]
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false
  tags                                            = { Name = "${var.prefix}-${each.key}" }
}

resource "aws_ec2_transit_gateway_route_table_association" "spoke" {
  for_each                       = var.spokes
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.spoke[each.key].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.spokes.id
}

resource "aws_ec2_transit_gateway_route_table_propagation" "spoke_to_platform" {
  for_each                       = var.spokes
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.spoke[each.key].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.platform.id
}

# ---------------------------------------------------------------- Sharing with other accounts

resource "aws_ram_resource_share" "hub" {
  name                      = "${var.prefix}-network-hub"
  allow_external_principals = false
}

resource "aws_ram_resource_association" "hub" {
  resource_arn       = aws_ec2_transit_gateway.hub.arn
  resource_share_arn = aws_ram_resource_share.hub.arn
}

resource "aws_ram_principal_association" "hub" {
  for_each           = toset(var.share_principals)
  principal          = each.value
  resource_share_arn = aws_ram_resource_share.hub.arn
}

# ---------------------------------------------------------------- Flow logs

resource "aws_kms_key" "logs" {
  description         = "${var.prefix} network flow logs"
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
        Condition = { ArnLike = { "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/${var.prefix}/network/*" } }
      },
    ]
  })
}

resource "aws_kms_alias" "logs" {
  name          = "alias/${var.prefix}-network-logs"
  target_key_id = aws_kms_key.logs.key_id
}

resource "aws_cloudwatch_log_group" "flow" {
  name              = "/${var.prefix}/network/flow-logs"
  retention_in_days = var.flow_log_retention_days
  kms_key_id        = aws_kms_key.logs.arn
}

resource "aws_iam_role" "flow_logs" {
  name = "${var.prefix}-flow-logs"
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

resource "aws_flow_log" "vpc" {
  for_each                 = local.vpc_ids
  vpc_id                   = each.value
  traffic_type             = "ALL"
  log_destination_type     = "cloud-watch-logs"
  log_destination          = aws_cloudwatch_log_group.flow.arn
  iam_role_arn             = aws_iam_role.flow_logs.arn
  max_aggregation_interval = 60
  tags                     = { Name = "${var.prefix}-${each.key}" }
}

resource "aws_flow_log" "transit_gateway" {
  transit_gateway_id       = aws_ec2_transit_gateway.hub.id
  traffic_type             = "ALL"
  log_destination_type     = "cloud-watch-logs"
  log_destination          = aws_cloudwatch_log_group.flow.arn
  iam_role_arn             = aws_iam_role.flow_logs.arn
  max_aggregation_interval = 60
  tags                     = { Name = "${var.prefix}-hub" }
}

resource "aws_cloudwatch_metric_alarm" "tgw_drops" {
  alarm_name          = "${var.prefix}-tgw-blackhole-drops"
  alarm_description   = "The transit gateway is dropping packets with no route. A route or attachment is probably missing."
  namespace           = "AWS/TransitGateway"
  metric_name         = "PacketDropCountNoRoute"
  dimensions          = { TransitGateway = aws_ec2_transit_gateway.hub.id }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 3
  threshold           = 100
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}
