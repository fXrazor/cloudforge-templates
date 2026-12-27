provider "azurerm" {
  features {}
}

data "azurerm_client_config" "current" {}
data "azurerm_subscription" "current" {}

locals {
  tags       = { platform = "ingress-hub", managed-by = "cloudforge" }
  hostnames  = { for site, _ in var.sites : site => "${site}.${var.domain}" }
  priorities = { for i, site in sort(keys(var.sites)) : site => 100 + i * 10 }
}

# ---------------------------------------------------------------- Shared

resource "azurerm_resource_group" "hub" {
  name     = "rg-${var.prefix}-ingress"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "site" {
  for_each = var.sites
  name     = "rg-${var.prefix}-${each.key}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_log_analytics_workspace" "ingress" {
  name                = "log-${var.prefix}-ingress"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  tags                = local.tags
}

resource "azurerm_application_insights" "sites" {
  name                = "appi-${var.prefix}-sites"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  workspace_id        = azurerm_log_analytics_workspace.ingress.id
  application_type    = "web"
  tags                = local.tags
}

# ---------------------------------------------------------------- Hub network

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-${var.prefix}-ingress"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  address_space       = [var.hub_cidr]
  tags                = local.tags
}

resource "azurerm_subnet" "gateway" {
  name                 = "snet-appgw"
  resource_group_name  = azurerm_resource_group.hub.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [cidrsubnet(var.hub_cidr, 2, 0)]
}

resource "azurerm_network_security_group" "gateway" {
  name                = "nsg-${var.prefix}-appgw"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  tags                = local.tags
}

# The gateway is the public entry point, so web ports are open to the internet; the WAF inspects them.
# trivy:ignore:AVD-AZU-0047
resource "azurerm_network_security_rule" "gateway_web" {
  name                        = "allow-web-from-internet"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_ranges     = ["80", "443"]
  source_address_prefix       = "Internet"
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.hub.name
  network_security_group_name = azurerm_network_security_group.gateway.name
}

# Application Gateway v2 needs these ports open for its control plane.
resource "azurerm_network_security_rule" "gateway_manager" {
  name                        = "allow-gateway-manager"
  priority                    = 110
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "65200-65535"
  source_address_prefix       = "GatewayManager"
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.hub.name
  network_security_group_name = azurerm_network_security_group.gateway.name
}

resource "azurerm_network_security_rule" "gateway_load_balancer" {
  name                        = "allow-azure-load-balancer"
  priority                    = 120
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "AzureLoadBalancer"
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.hub.name
  network_security_group_name = azurerm_network_security_group.gateway.name
}

resource "azurerm_subnet_network_security_group_association" "gateway" {
  subnet_id                 = azurerm_subnet.gateway.id
  network_security_group_id = azurerm_network_security_group.gateway.id
}

resource "azurerm_monitor_diagnostic_setting" "hub_vnet" {
  name                       = "to-${var.prefix}-ingress"
  target_resource_id         = azurerm_virtual_network.hub.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.ingress.id

  enabled_metric {
    category = "AllMetrics"
  }
}

# ---------------------------------------------------------------- Certificate

resource "azurerm_user_assigned_identity" "gateway" {
  name                = "id-${var.prefix}-appgw"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  tags                = local.tags
}

# Terraform writes the certificate, so the vault accepts public calls. Restrict network_acls once it exists,
# or replace the self-signed certificate with one from your CA.
# trivy:ignore:AVD-AZU-0013
resource "azurerm_key_vault" "certs" {
  name                       = "kv-${substr(replace(var.prefix, "-", ""), 0, 12)}-${substr(md5(data.azurerm_subscription.current.id), 0, 6)}"
  location                   = azurerm_resource_group.hub.location
  resource_group_name        = azurerm_resource_group.hub.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = true
  soft_delete_retention_days = 7
  tags                       = local.tags

  network_acls {
    default_action = "Allow"
    bypass         = "AzureServices"
  }
}

resource "azurerm_role_assignment" "deployer_certificates" {
  scope                = azurerm_key_vault.certs.id
  role_definition_name = "Key Vault Certificates Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "gateway_secrets" {
  scope                = azurerm_key_vault.certs.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.gateway.principal_id
}

# A self-signed wildcard certificate so HTTPS works on day one. Import your CA-issued certificate under
# the same name to replace it; the gateway picks up the new version automatically.
resource "azurerm_key_vault_certificate" "wildcard" {
  name         = "wildcard-${replace(var.domain, ".", "-")}"
  key_vault_id = azurerm_key_vault.certs.id

  certificate_policy {
    issuer_parameters {
      name = "Self"
    }
    key_properties {
      exportable = true
      key_size   = 2048
      key_type   = "RSA"
      reuse_key  = false
    }
    lifetime_action {
      action {
        action_type = "AutoRenew"
      }
      trigger {
        days_before_expiry = 30
      }
    }
    secret_properties {
      content_type = "application/x-pkcs12"
    }
    x509_certificate_properties {
      subject            = "CN=*.${var.domain}"
      validity_in_months = 12
      key_usage          = ["digitalSignature", "keyEncipherment"]
      extended_key_usage = ["1.3.6.1.5.5.7.3.1"]
      subject_alternative_names {
        dns_names = concat(["*.${var.domain}"], values(local.hostnames))
      }
    }
  }
  depends_on = [azurerm_role_assignment.deployer_certificates]
}

resource "azurerm_monitor_diagnostic_setting" "vault" {
  name                       = "to-${var.prefix}-ingress"
  target_resource_id         = azurerm_key_vault.certs.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.ingress.id

  enabled_log {
    category_group = "audit"
  }
}

# ---------------------------------------------------------------- WAF and gateway

resource "azurerm_web_application_firewall_policy" "ingress" {
  name                = "waf-${var.prefix}-ingress"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name

  policy_settings {
    enabled                     = true
    mode                        = var.waf_mode
    request_body_check          = true
    max_request_body_size_in_kb = 128
    file_upload_limit_in_mb     = 100
  }

  managed_rules {
    managed_rule_set {
      type    = "OWASP"
      version = "3.2"
    }
    managed_rule_set {
      type    = "Microsoft_BotManagerRuleSet"
      version = "1.0"
    }
  }

  custom_rules {
    name                 = "RateLimitPerClient"
    priority             = 10
    rule_type            = "RateLimitRule"
    action               = "Block"
    rate_limit_duration  = "OneMin"
    rate_limit_threshold = var.rate_limit_per_minute
    group_rate_limit_by  = "ClientAddr"

    match_conditions {
      match_variables {
        variable_name = "RemoteAddr"
      }
      operator           = "IPMatch"
      negation_condition = true
      match_values       = ["255.255.255.255/32"]
    }
  }

  dynamic "custom_rules" {
    for_each = length(var.blocked_countries) > 0 ? [1] : []
    content {
      name      = "BlockCountries"
      priority  = 20
      rule_type = "MatchRule"
      action    = "Block"

      match_conditions {
        match_variables {
          variable_name = "RemoteAddr"
        }
        operator     = "GeoMatch"
        match_values = var.blocked_countries
      }
    }
  }
  tags = local.tags
}

resource "azurerm_public_ip" "gateway" {
  name                = "pip-${var.prefix}-appgw"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  domain_name_label   = "${var.prefix}-ingress-${substr(md5(data.azurerm_subscription.current.id), 0, 6)}"
  tags                = local.tags
}

resource "azurerm_application_gateway" "ingress" {
  name                = "agw-${var.prefix}-ingress"
  location            = azurerm_resource_group.hub.location
  resource_group_name = azurerm_resource_group.hub.name
  zones               = ["1", "2", "3"]
  firewall_policy_id  = azurerm_web_application_firewall_policy.ingress.id
  http2_enabled       = true

  sku {
    name = "WAF_v2"
    tier = "WAF_v2"
  }

  autoscale_configuration {
    min_capacity = var.min_capacity
    max_capacity = var.max_capacity
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.gateway.id]
  }

  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101"
  }

  gateway_ip_configuration {
    name      = "gateway"
    subnet_id = azurerm_subnet.gateway.id
  }

  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.gateway.id
  }

  frontend_port {
    name = "http"
    port = 80
  }

  frontend_port {
    name = "https"
    port = 443
  }

  ssl_certificate {
    name                = "wildcard"
    key_vault_secret_id = azurerm_key_vault_certificate.wildcard.versionless_secret_id
  }

  # Every plain HTTP request is redirected to HTTPS on the same host name.
  dynamic "http_listener" {
    for_each = local.hostnames
    content {
      name                           = "http-${http_listener.key}"
      frontend_ip_configuration_name = "public"
      frontend_port_name             = "http"
      protocol                       = "Http"
      host_name                      = http_listener.value
    }
  }

  dynamic "redirect_configuration" {
    for_each = var.sites
    content {
      name                 = "to-https-${redirect_configuration.key}"
      redirect_type        = "Permanent"
      target_listener_name = "https-${redirect_configuration.key}"
      include_path         = true
      include_query_string = true
    }
  }

  dynamic "request_routing_rule" {
    for_each = var.sites
    content {
      name                        = "http-${request_routing_rule.key}"
      rule_type                   = "Basic"
      http_listener_name          = "http-${request_routing_rule.key}"
      redirect_configuration_name = "to-https-${request_routing_rule.key}"
      priority                    = local.priorities[request_routing_rule.key] + 5
    }
  }

  dynamic "backend_address_pool" {
    for_each = var.sites
    content {
      name  = backend_address_pool.key
      fqdns = [azurerm_linux_web_app.site[backend_address_pool.key].default_hostname]
    }
  }

  dynamic "probe" {
    for_each = var.sites
    content {
      name                                      = probe.key
      protocol                                  = "Https"
      path                                      = "/"
      interval                                  = 30
      timeout                                   = 30
      unhealthy_threshold                       = 3
      pick_host_name_from_backend_http_settings = true
    }
  }

  dynamic "backend_http_settings" {
    for_each = var.sites
    content {
      name                                = backend_http_settings.key
      port                                = 443
      protocol                            = "Https"
      cookie_based_affinity               = "Disabled"
      request_timeout                     = 30
      pick_host_name_from_backend_address = true
      probe_name                          = backend_http_settings.key
    }
  }

  dynamic "http_listener" {
    for_each = local.hostnames
    content {
      name                           = "https-${http_listener.key}"
      frontend_ip_configuration_name = "public"
      frontend_port_name             = "https"
      protocol                       = "Https"
      host_name                      = http_listener.value
      ssl_certificate_name           = "wildcard"
      require_sni                    = true
    }
  }

  dynamic "request_routing_rule" {
    for_each = var.sites
    content {
      name                       = request_routing_rule.key
      rule_type                  = "Basic"
      http_listener_name         = "https-${request_routing_rule.key}"
      backend_address_pool_name  = request_routing_rule.key
      backend_http_settings_name = request_routing_rule.key
      priority                   = local.priorities[request_routing_rule.key]
    }
  }

  tags       = local.tags
  depends_on = [azurerm_role_assignment.gateway_secrets]
}

resource "azurerm_monitor_diagnostic_setting" "gateway" {
  name                           = "to-${var.prefix}-ingress"
  target_resource_id             = azurerm_application_gateway.ingress.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.ingress.id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "ApplicationGatewayAccessLog"
  }
  enabled_log {
    category = "ApplicationGatewayFirewallLog"
  }
  enabled_metric {
    category = "AllMetrics"
  }
}

# ---------------------------------------------------------------- Private DNS for the backends

resource "azurerm_private_dns_zone" "web" {
  name                = "privatelink.azurewebsites.net"
  resource_group_name = azurerm_resource_group.hub.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "hub" {
  name                = "hub"
  private_dns_zone_id = azurerm_private_dns_zone.web.id
  virtual_network_id  = azurerm_virtual_network.hub.id
}

resource "azurerm_private_dns_zone_virtual_network_link" "site" {
  for_each            = var.sites
  name                = each.key
  private_dns_zone_id = azurerm_private_dns_zone.web.id
  virtual_network_id  = azurerm_virtual_network.site[each.key].id
}

# ---------------------------------------------------------------- Spokes: one private web app each

resource "azurerm_virtual_network" "site" {
  for_each            = var.sites
  name                = "vnet-${var.prefix}-${each.key}"
  location            = azurerm_resource_group.site[each.key].location
  resource_group_name = azurerm_resource_group.site[each.key].name
  address_space       = [each.value]
  tags                = local.tags
}

resource "azurerm_subnet" "integration" {
  for_each             = var.sites
  name                 = "snet-integration"
  resource_group_name  = azurerm_resource_group.site[each.key].name
  virtual_network_name = azurerm_virtual_network.site[each.key].name
  address_prefixes     = [cidrsubnet(each.value, 2, 0)]

  delegation {
    name = "app-service"
    service_delegation {
      name    = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }
}

resource "azurerm_subnet" "endpoints" {
  for_each             = var.sites
  name                 = "snet-endpoints"
  resource_group_name  = azurerm_resource_group.site[each.key].name
  virtual_network_name = azurerm_virtual_network.site[each.key].name
  address_prefixes     = [cidrsubnet(each.value, 2, 1)]

  # Without this, Azure ignores the NSG rules below for private endpoints.
  private_endpoint_network_policies = "NetworkSecurityGroupEnabled"
}

resource "azurerm_network_security_group" "endpoints" {
  for_each            = var.sites
  name                = "nsg-${var.prefix}-${each.key}-endpoints"
  location            = azurerm_resource_group.site[each.key].location
  resource_group_name = azurerm_resource_group.site[each.key].name
  tags                = local.tags
}

resource "azurerm_network_security_rule" "endpoints_from_gateway" {
  for_each                    = var.sites
  name                        = "allow-https-from-gateway"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "443"
  source_address_prefix       = cidrsubnet(var.hub_cidr, 2, 0)
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.site[each.key].name
  network_security_group_name = azurerm_network_security_group.endpoints[each.key].name
}

resource "azurerm_network_security_rule" "endpoints_deny_rest" {
  for_each                    = var.sites
  name                        = "deny-other-vnet-inbound"
  priority                    = 4000
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "VirtualNetwork"
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.site[each.key].name
  network_security_group_name = azurerm_network_security_group.endpoints[each.key].name
}

resource "azurerm_subnet_network_security_group_association" "endpoints" {
  for_each                  = var.sites
  subnet_id                 = azurerm_subnet.endpoints[each.key].id
  network_security_group_id = azurerm_network_security_group.endpoints[each.key].id
}

resource "azurerm_virtual_network_peering" "hub_to_site" {
  for_each                     = var.sites
  name                         = "hub-to-${each.key}"
  resource_group_name          = azurerm_resource_group.hub.name
  virtual_network_name         = azurerm_virtual_network.hub.name
  remote_virtual_network_id    = azurerm_virtual_network.site[each.key].id
  allow_virtual_network_access = true
}

resource "azurerm_virtual_network_peering" "site_to_hub" {
  for_each                     = var.sites
  name                         = "${each.key}-to-hub"
  resource_group_name          = azurerm_resource_group.site[each.key].name
  virtual_network_name         = azurerm_virtual_network.site[each.key].name
  remote_virtual_network_id    = azurerm_virtual_network.hub.id
  allow_virtual_network_access = true
}

resource "azurerm_service_plan" "site" {
  for_each               = var.sites
  name                   = "asp-${var.prefix}-${each.key}"
  location               = azurerm_resource_group.site[each.key].location
  resource_group_name    = azurerm_resource_group.site[each.key].name
  os_type                = "Linux"
  sku_name               = var.app_sku
  zone_balancing_enabled = true
  worker_count           = 3
  tags                   = local.tags
}

resource "azurerm_linux_web_app" "site" {
  for_each                      = var.sites
  name                          = "app-${var.prefix}-${each.key}-${substr(md5(data.azurerm_subscription.current.id), 0, 6)}"
  location                      = azurerm_resource_group.site[each.key].location
  resource_group_name           = azurerm_resource_group.site[each.key].name
  service_plan_id               = azurerm_service_plan.site[each.key].id
  https_only                    = true
  public_network_access_enabled = false
  virtual_network_subnet_id     = azurerm_subnet.integration[each.key].id

  identity {
    type = "SystemAssigned"
  }

  site_config {
    always_on                         = true
    ftps_state                        = "Disabled"
    minimum_tls_version               = "1.2"
    http2_enabled                     = true
    vnet_route_all_enabled            = true
    health_check_path                 = "/"
    health_check_eviction_time_in_min = 5

    application_stack {
      node_version = "20-lts"
    }
  }

  app_settings = {
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.sites.connection_string
    PUBLIC_HOSTNAME                       = local.hostnames[each.key]
  }
  tags = local.tags
}

resource "azurerm_private_endpoint" "site" {
  for_each            = var.sites
  name                = "pe-${var.prefix}-${each.key}"
  location            = azurerm_resource_group.site[each.key].location
  resource_group_name = azurerm_resource_group.site[each.key].name
  subnet_id           = azurerm_subnet.endpoints[each.key].id

  private_service_connection {
    name                           = "web"
    private_connection_resource_id = azurerm_linux_web_app.site[each.key].id
    subresource_names              = ["sites"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "web"
    private_dns_zone_ids = [azurerm_private_dns_zone.web.id]
  }
  tags = local.tags
}

resource "azurerm_monitor_diagnostic_setting" "site" {
  for_each                   = var.sites
  name                       = "to-${var.prefix}-ingress"
  target_resource_id         = azurerm_linux_web_app.site[each.key].id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.ingress.id

  enabled_log {
    category = "AppServiceHTTPLogs"
  }
  enabled_log {
    category = "AppServiceConsoleLogs"
  }
  enabled_metric {
    category = "AllMetrics"
  }
}

# ---------------------------------------------------------------- Governance

resource "azurerm_resource_group_policy_assignment" "waf_required" {
  name                 = "appgw-waf-required"
  display_name         = "Web Application Firewall should be enabled for Application Gateway"
  resource_group_id    = azurerm_resource_group.hub.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/564feb30-bf6a-4854-b4bb-0d2d2d1e6c66"
  enforce              = var.enforce_policy
}

resource "azurerm_resource_group_policy_assignment" "sites_private" {
  for_each             = var.sites
  name                 = "app-no-public-access"
  display_name         = "App Service apps should disable public network access (${each.key})"
  resource_group_id    = azurerm_resource_group.site[each.key].id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/1b5ef780-c53c-4a64-87f3-bb9c8c8094ba"
  enforce              = var.enforce_policy
  parameters           = jsonencode({ effect = { value = "Deny" } })
}

resource "azurerm_resource_group_policy_assignment" "sites_https" {
  for_each             = var.sites
  name                 = "app-https-only"
  display_name         = "App Service apps should only be accessible over HTTPS (${each.key})"
  resource_group_id    = azurerm_resource_group.site[each.key].id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/a4af4a39-4135-47fb-b175-47fbdf85311d"
  enforce              = var.enforce_policy
}

# ---------------------------------------------------------------- Alerts

resource "azurerm_monitor_action_group" "ingress" {
  name                = "ag-${var.prefix}-ingress"
  resource_group_name = azurerm_resource_group.hub.name
  short_name          = "ingress"

  dynamic "email_receiver" {
    for_each = var.alert_email == "" ? [] : [var.alert_email]
    content {
      name                    = "web-team"
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }
  tags = local.tags
}

resource "azurerm_monitor_metric_alert" "unhealthy_backends" {
  name                = "alert-${var.prefix}-unhealthy-backends"
  resource_group_name = azurerm_resource_group.hub.name
  scopes              = [azurerm_application_gateway.ingress.id]
  description         = "At least one site has no healthy backend."
  severity            = 1
  frequency           = "PT1M"
  window_size         = "PT5M"

  criteria {
    metric_namespace = "Microsoft.Network/applicationGateways"
    metric_name      = "UnhealthyHostCount"
    aggregation      = "Maximum"
    operator         = "GreaterThan"
    threshold        = 0
  }

  action {
    action_group_id = azurerm_monitor_action_group.ingress.id
  }
  tags = local.tags
}

resource "azurerm_monitor_metric_alert" "failed_requests" {
  name                = "alert-${var.prefix}-failed-requests"
  resource_group_name = azurerm_resource_group.hub.name
  scopes              = [azurerm_application_gateway.ingress.id]
  description         = "The gateway is failing many requests (5xx from the gateway itself)."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.Network/applicationGateways"
    metric_name      = "FailedRequests"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = 100
  }

  action {
    action_group_id = azurerm_monitor_action_group.ingress.id
  }
  tags = local.tags
}

resource "azurerm_monitor_activity_log_alert" "waf_policy_changed" {
  name                = "alert-${var.prefix}-waf-policy-changed"
  resource_group_name = azurerm_resource_group.hub.name
  location            = "global"
  scopes              = [azurerm_resource_group.hub.id]
  description         = "Someone changed the WAF policy."

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Network/ApplicationGatewayWebApplicationFirewallPolicies/write"
  }

  action {
    action_group_id = azurerm_monitor_action_group.ingress.id
  }
  tags = local.tags
}
