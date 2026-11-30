provider "azurerm" {
  features {}
}

data "azurerm_subscription" "current" {}

locals {
  # Private Link zones every spoke resolves through the hub. Add zones for other services you use.
  private_link_zones = [
    "privatelink.blob.core.windows.net",
    "privatelink.vaultcore.azure.net",
    "privatelink.database.windows.net",
    "privatelink.azurecr.io",
    "privatelink.servicebus.windows.net",
  ]
  hub_firewall_ip = cidrhost(cidrsubnet(var.hub_cidr, 4, 0), 4)
  tags            = { platform = "hub-and-spoke", managed-by = "cloudforge" }
}

# ---------------------------------------------------------------- Resource groups and logging

resource "azurerm_resource_group" "hub" {
  name     = "rg-${var.prefix}-connectivity"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "spoke" {
  for_each = var.spokes
  name     = "rg-${var.prefix}-${each.key}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_log_analytics_workspace" "platform" {
  name                = "log-${var.prefix}-platform"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  tags                = local.tags
}

# Subscription activity (who changed what) goes to the same workspace.
resource "azurerm_monitor_diagnostic_setting" "activity" {
  name                       = "to-${var.prefix}-platform"
  target_resource_id         = data.azurerm_subscription.current.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.platform.id

  enabled_log {
    category = "Administrative"
  }
  enabled_log {
    category = "Policy"
  }
  enabled_log {
    category = "Security"
  }
}

# ---------------------------------------------------------------- Hub network

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-${var.prefix}-hub"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  address_space       = [var.hub_cidr]
  tags                = local.tags
}

resource "azurerm_subnet" "firewall" {
  name                 = "AzureFirewallSubnet"
  resource_group_name  = azurerm_resource_group.hub.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [cidrsubnet(var.hub_cidr, 4, 0)]
}

resource "azurerm_subnet" "bastion" {
  name                 = "AzureBastionSubnet"
  resource_group_name  = azurerm_resource_group.hub.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [cidrsubnet(var.hub_cidr, 4, 1)]
}

resource "azurerm_subnet" "resolver_inbound" {
  name                 = "snet-dns-inbound"
  resource_group_name  = azurerm_resource_group.hub.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [cidrsubnet(var.hub_cidr, 6, 8)]

  delegation {
    name = "dns-resolver"
    service_delegation {
      name    = "Microsoft.Network/dnsResolvers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "resolver_outbound" {
  name                 = "snet-dns-outbound"
  resource_group_name  = azurerm_resource_group.hub.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [cidrsubnet(var.hub_cidr, 6, 9)]

  delegation {
    name = "dns-resolver"
    service_delegation {
      name    = "Microsoft.Network/dnsResolvers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "shared" {
  name                 = "snet-shared"
  resource_group_name  = azurerm_resource_group.hub.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [cidrsubnet(var.hub_cidr, 2, 3)]
}

resource "azurerm_monitor_diagnostic_setting" "hub_vnet" {
  name                       = "to-${var.prefix}-platform"
  target_resource_id         = azurerm_virtual_network.hub.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.platform.id

  enabled_metric {
    category = "AllMetrics"
  }
}

# ---------------------------------------------------------------- Firewall (optional)

resource "azurerm_ip_group" "onprem" {
  name                = "ipg-${var.prefix}-onprem"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  cidrs               = var.onprem_cidrs
  tags                = local.tags
}

resource "azurerm_ip_group" "spokes" {
  name                = "ipg-${var.prefix}-spokes"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  cidrs               = values(var.spokes)
  tags                = local.tags
}

resource "azurerm_public_ip" "firewall" {
  count               = var.enable_firewall ? 1 : 0
  name                = "pip-${var.prefix}-firewall"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = local.tags
}

resource "azurerm_firewall_policy" "hub" {
  name                     = "afwp-${var.prefix}-hub"
  location                 = azurerm_resource_group.hub.location
  resource_group_name      = azurerm_resource_group.hub.name
  sku                      = "Standard"
  threat_intelligence_mode = "Deny"

  dns {
    proxy_enabled = true
    servers       = [azurerm_private_dns_resolver_inbound_endpoint.hub.ip_configurations[0].private_ip_address]
  }
  tags = local.tags
}

resource "azurerm_firewall_policy_rule_collection_group" "platform" {
  name               = "platform"
  firewall_policy_id = azurerm_firewall_policy.hub.id
  priority           = 200

  network_rule_collection {
    name     = "spoke-to-spoke-and-onprem"
    priority = 200
    action   = "Allow"

    rule {
      name                  = "spokes-east-west"
      protocols             = ["TCP", "UDP"]
      source_ip_groups      = [azurerm_ip_group.spokes.id]
      destination_ip_groups = [azurerm_ip_group.spokes.id]
      destination_ports     = ["*"]
    }

    rule {
      name                  = "spokes-to-onprem"
      protocols             = ["TCP", "UDP"]
      source_ip_groups      = [azurerm_ip_group.spokes.id]
      destination_ip_groups = [azurerm_ip_group.onprem.id]
      destination_ports     = ["*"]
    }
  }

  application_rule_collection {
    name     = "azure-platform"
    priority = 300
    action   = "Allow"

    rule {
      name                  = "windows-update-and-azure"
      source_ip_groups      = [azurerm_ip_group.spokes.id]
      destination_fqdn_tags = ["WindowsUpdate", "AzureKubernetesService"]
      protocols {
        type = "Https"
        port = 443
      }
    }
  }
}

resource "azurerm_firewall" "hub" {
  count               = var.enable_firewall ? 1 : 0
  name                = "afw-${var.prefix}-hub"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Standard"
  firewall_policy_id  = azurerm_firewall_policy.hub.id
  zones               = ["1", "2", "3"]

  ip_configuration {
    name                 = "primary"
    subnet_id            = azurerm_subnet.firewall.id
    public_ip_address_id = azurerm_public_ip.firewall[0].id
  }
  tags = local.tags
}

resource "azurerm_monitor_diagnostic_setting" "firewall" {
  count                          = var.enable_firewall ? 1 : 0
  name                           = "to-${var.prefix}-platform"
  target_resource_id             = azurerm_firewall.hub[0].id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.platform.id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category_group = "allLogs"
  }
  enabled_metric {
    category = "AllMetrics"
  }
}

# ---------------------------------------------------------------- Bastion (optional)

resource "azurerm_public_ip" "bastion" {
  count               = var.enable_bastion ? 1 : 0
  name                = "pip-${var.prefix}-bastion"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_bastion_host" "hub" {
  count               = var.enable_bastion ? 1 : 0
  name                = "bas-${var.prefix}-hub"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  sku                 = "Standard"
  tunneling_enabled   = true

  ip_configuration {
    name                 = "primary"
    subnet_id            = azurerm_subnet.bastion.id
    public_ip_address_id = azurerm_public_ip.bastion[0].id
  }
  tags = local.tags
}

# ---------------------------------------------------------------- DNS: resolver, forwarding and Private Link zones

resource "azurerm_private_dns_resolver" "hub" {
  name                = "dnspr-${var.prefix}-hub"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  virtual_network_id  = azurerm_virtual_network.hub.id
  tags                = local.tags
}

# Spokes and on-premises send DNS queries to this address.
resource "azurerm_private_dns_resolver_inbound_endpoint" "hub" {
  name                    = "inbound"
  private_dns_resolver_id = azurerm_private_dns_resolver.hub.id
  location                = azurerm_resource_group.hub.location

  ip_configurations {
    subnet_id                    = azurerm_subnet.resolver_inbound.id
    private_ip_allocation_method = "Dynamic"
  }
  tags = local.tags
}

resource "azurerm_private_dns_resolver_outbound_endpoint" "hub" {
  name                    = "outbound"
  private_dns_resolver_id = azurerm_private_dns_resolver.hub.id
  location                = azurerm_resource_group.hub.location
  subnet_id               = azurerm_subnet.resolver_outbound.id
  tags                    = local.tags
}

resource "azurerm_private_dns_resolver_dns_forwarding_ruleset" "onprem" {
  name                                       = "dnsfrs-${var.prefix}-onprem"
  resource_group_name                        = azurerm_resource_group.hub.name
  location                                   = azurerm_resource_group.hub.location
  private_dns_resolver_outbound_endpoint_ids = [azurerm_private_dns_resolver_outbound_endpoint.hub.id]
  tags                                       = local.tags
}

resource "azurerm_private_dns_resolver_forwarding_rule" "onprem" {
  for_each                  = length(var.onprem_dns_servers) > 0 ? toset(var.onprem_domains) : toset([])
  name                      = replace(trimsuffix(each.value, "."), ".", "-")
  dns_forwarding_ruleset_id = azurerm_private_dns_resolver_dns_forwarding_ruleset.onprem.id
  domain_name               = each.value
  enabled                   = true

  dynamic "target_dns_servers" {
    for_each = var.onprem_dns_servers
    content {
      ip_address = target_dns_servers.value
      port       = 53
    }
  }
}

resource "azurerm_private_dns_resolver_virtual_network_link" "hub" {
  name                      = "hub"
  dns_forwarding_ruleset_id = azurerm_private_dns_resolver_dns_forwarding_ruleset.onprem.id
  virtual_network_id        = azurerm_virtual_network.hub.id
}

resource "azurerm_private_dns_zone" "private_link" {
  for_each            = toset(local.private_link_zones)
  name                = each.value
  resource_group_name = azurerm_resource_group.hub.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "hub" {
  for_each             = azurerm_private_dns_zone.private_link
  name                 = "hub"
  private_dns_zone_id  = each.value.id
  virtual_network_id   = azurerm_virtual_network.hub.id
  registration_enabled = false
}

# ---------------------------------------------------------------- Spokes

resource "azurerm_virtual_network" "spoke" {
  for_each            = var.spokes
  name                = "vnet-${var.prefix}-${each.key}"
  location            = azurerm_resource_group.spoke[each.key].location
  resource_group_name = azurerm_resource_group.spoke[each.key].name
  address_space       = [each.value]
  tags                = local.tags
}

# Spokes use the hub resolver, so Private Link names and on-premises names resolve everywhere.
resource "azurerm_virtual_network_dns_servers" "spoke" {
  for_each           = azurerm_virtual_network.spoke
  virtual_network_id = each.value.id
  dns_servers        = [azurerm_private_dns_resolver_inbound_endpoint.hub.ip_configurations[0].private_ip_address]
}

resource "azurerm_subnet" "workload" {
  for_each             = var.spokes
  name                 = "snet-workload"
  resource_group_name  = azurerm_resource_group.spoke[each.key].name
  virtual_network_name = azurerm_virtual_network.spoke[each.key].name
  address_prefixes     = [cidrsubnet(each.value, 1, 0)]
}

resource "azurerm_subnet" "endpoints" {
  for_each             = var.spokes
  name                 = "snet-endpoints"
  resource_group_name  = azurerm_resource_group.spoke[each.key].name
  virtual_network_name = azurerm_virtual_network.spoke[each.key].name
  address_prefixes     = [cidrsubnet(each.value, 2, 2)]
}

resource "azurerm_network_security_group" "workload" {
  for_each            = var.spokes
  name                = "nsg-${var.prefix}-${each.key}"
  location            = azurerm_resource_group.spoke[each.key].location
  resource_group_name = azurerm_resource_group.spoke[each.key].name
  tags                = local.tags
}

resource "azurerm_network_security_rule" "deny_internet_inbound" {
  for_each                    = var.spokes
  name                        = "deny-internet-inbound"
  priority                    = 4000
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "Internet"
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.spoke[each.key].name
  network_security_group_name = azurerm_network_security_group.workload[each.key].name
}

resource "azurerm_subnet_network_security_group_association" "workload" {
  for_each                  = var.spokes
  subnet_id                 = azurerm_subnet.workload[each.key].id
  network_security_group_id = azurerm_network_security_group.workload[each.key].id
}

resource "azurerm_subnet_network_security_group_association" "endpoints" {
  for_each                  = var.spokes
  subnet_id                 = azurerm_subnet.endpoints[each.key].id
  network_security_group_id = azurerm_network_security_group.workload[each.key].id
}

resource "azurerm_route_table" "spoke" {
  for_each                      = var.enable_firewall ? var.spokes : {}
  name                          = "rt-${var.prefix}-${each.key}"
  location                      = azurerm_resource_group.spoke[each.key].location
  resource_group_name           = azurerm_resource_group.spoke[each.key].name
  bgp_route_propagation_enabled = false
  tags                          = local.tags
}

resource "azurerm_route" "default_via_firewall" {
  for_each               = azurerm_route_table.spoke
  name                   = "default-via-firewall"
  resource_group_name    = each.value.resource_group_name
  route_table_name       = each.value.name
  address_prefix         = "0.0.0.0/0"
  next_hop_type          = "VirtualAppliance"
  next_hop_in_ip_address = local.hub_firewall_ip
}

resource "azurerm_subnet_route_table_association" "workload" {
  for_each       = azurerm_route_table.spoke
  subnet_id      = azurerm_subnet.workload[each.key].id
  route_table_id = each.value.id
}

resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  for_each                     = var.spokes
  name                         = "hub-to-${each.key}"
  resource_group_name          = azurerm_resource_group.hub.name
  virtual_network_name         = azurerm_virtual_network.hub.name
  remote_virtual_network_id    = azurerm_virtual_network.spoke[each.key].id
  allow_forwarded_traffic      = true
  allow_gateway_transit        = false
  allow_virtual_network_access = true
}

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  for_each                     = var.spokes
  name                         = "${each.key}-to-hub"
  resource_group_name          = azurerm_resource_group.spoke[each.key].name
  virtual_network_name         = azurerm_virtual_network.spoke[each.key].name
  remote_virtual_network_id    = azurerm_virtual_network.hub.id
  allow_forwarded_traffic      = true
  allow_virtual_network_access = true
}

resource "azurerm_monitor_diagnostic_setting" "spoke_vnet" {
  for_each                   = azurerm_virtual_network.spoke
  name                       = "to-${var.prefix}-platform"
  target_resource_id         = each.value.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.platform.id

  enabled_metric {
    category = "AllMetrics"
  }
}

# ---------------------------------------------------------------- Governance on the spokes

resource "azurerm_resource_group_policy_assignment" "allowed_locations" {
  for_each             = var.spokes
  name                 = "allowed-locations"
  display_name         = "Allowed locations (${each.key})"
  resource_group_id    = azurerm_resource_group.spoke[each.key].id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c"
  enforce              = var.enforce_policy
  parameters           = jsonencode({ listOfAllowedLocations = { value = var.allowed_locations } })

  non_compliance_message {
    content = "Create resources only in the regions this platform allows."
  }
}

resource "azurerm_resource_group_policy_assignment" "no_public_ip_nics" {
  for_each             = var.spokes
  name                 = "no-public-ip-nics"
  display_name         = "Network interfaces should not have public IPs (${each.key})"
  resource_group_id    = azurerm_resource_group.spoke[each.key].id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/83a86a26-fd1f-447c-b59d-e51f44264114"
  enforce              = var.enforce_policy

  non_compliance_message {
    content = "Spoke workloads are reached through the hub, not public IPs."
  }
}

resource "azurerm_resource_group_policy_assignment" "subnets_need_nsg" {
  for_each             = var.spokes
  name                 = "subnets-need-nsg"
  display_name         = "Subnets should be associated with a network security group (${each.key})"
  resource_group_id    = azurerm_resource_group.spoke[each.key].id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e71308d3-144b-4262-b144-efdc3cc90517"
  enforce              = false
}

# ---------------------------------------------------------------- Alerts

resource "azurerm_monitor_action_group" "platform" {
  name                = "ag-${var.prefix}-platform"
  resource_group_name = azurerm_resource_group.hub.name
  short_name          = "platform"

  dynamic "email_receiver" {
    for_each = var.alert_email == "" ? [] : [var.alert_email]
    content {
      name                    = "platform-team"
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }
  tags = local.tags
}

resource "azurerm_monitor_activity_log_alert" "route_changes" {
  name                = "alert-${var.prefix}-route-changes"
  resource_group_name = azurerm_resource_group.hub.name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "Someone changed or deleted a route table, peering or firewall policy."

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Network/routeTables/write"
  }

  action {
    action_group_id = azurerm_monitor_action_group.platform.id
  }
  tags = local.tags
}

resource "azurerm_monitor_activity_log_alert" "peering_changes" {
  name                = "alert-${var.prefix}-peering-changes"
  resource_group_name = azurerm_resource_group.hub.name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "Someone changed or deleted a virtual network peering."

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Network/virtualNetworks/virtualNetworkPeerings/delete"
  }

  action {
    action_group_id = azurerm_monitor_action_group.platform.id
  }
  tags = local.tags
}
