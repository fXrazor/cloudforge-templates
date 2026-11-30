provider "azurerm" {
  features {}
}

data "azurerm_client_config" "current" {}
data "azurerm_subscription" "current" {}

locals {
  tags         = { platform = "landing-zones", managed-by = "cloudforge" }
  suffix       = substr(md5(data.azurerm_subscription.current.id), 0, 8)
  builtin      = "/providers/Microsoft.Authorization/policyDefinitions"
  activity_dne = toset(["Monitoring Contributor", "Log Analytics Contributor"])
  placed       = merge(var.corp_subscriptions, var.online_subscriptions, var.sandbox_subscriptions)
}

# ---------------------------------------------------------------- Management group hierarchy

resource "azurerm_management_group" "root" {
  name         = "${var.prefix}-root"
  display_name = title(var.prefix)
}

resource "azurerm_management_group" "platform" {
  name                       = "${var.prefix}-platform"
  display_name               = "Platform"
  parent_management_group_id = azurerm_management_group.root.id
}

resource "azurerm_management_group" "management" {
  name                       = "${var.prefix}-management"
  display_name               = "Management"
  parent_management_group_id = azurerm_management_group.platform.id
}

resource "azurerm_management_group" "connectivity" {
  name                       = "${var.prefix}-connectivity"
  display_name               = "Connectivity"
  parent_management_group_id = azurerm_management_group.platform.id
}

resource "azurerm_management_group" "identity" {
  name                       = "${var.prefix}-identity"
  display_name               = "Identity"
  parent_management_group_id = azurerm_management_group.platform.id
}

resource "azurerm_management_group" "landing_zones" {
  name                       = "${var.prefix}-landingzones"
  display_name               = "Landing zones"
  parent_management_group_id = azurerm_management_group.root.id
}

resource "azurerm_management_group" "corp" {
  name                       = "${var.prefix}-corp"
  display_name               = "Corp"
  parent_management_group_id = azurerm_management_group.landing_zones.id
}

resource "azurerm_management_group" "online" {
  name                       = "${var.prefix}-online"
  display_name               = "Online"
  parent_management_group_id = azurerm_management_group.landing_zones.id
}

resource "azurerm_management_group" "sandbox" {
  name                       = "${var.prefix}-sandbox"
  display_name               = "Sandbox"
  parent_management_group_id = azurerm_management_group.root.id
}

resource "azurerm_management_group" "decommissioned" {
  name                       = "${var.prefix}-decommissioned"
  display_name               = "Decommissioned"
  parent_management_group_id = azurerm_management_group.root.id
}

resource "azurerm_management_group_subscription_association" "corp" {
  for_each            = var.corp_subscriptions
  management_group_id = azurerm_management_group.corp.id
  subscription_id     = "/subscriptions/${each.value}"
}

resource "azurerm_management_group_subscription_association" "online" {
  for_each            = var.online_subscriptions
  management_group_id = azurerm_management_group.online.id
  subscription_id     = "/subscriptions/${each.value}"
}

resource "azurerm_management_group_subscription_association" "sandbox" {
  for_each            = var.sandbox_subscriptions
  management_group_id = azurerm_management_group.sandbox.id
  subscription_id     = "/subscriptions/${each.value}"
}

resource "azurerm_management_group_subscription_association" "management" {
  count               = var.place_current_subscription ? 1 : 0
  management_group_id = azurerm_management_group.management.id
  subscription_id     = data.azurerm_subscription.current.id
}

# ---------------------------------------------------------------- Central logging

resource "azurerm_resource_group" "management" {
  name     = "rg-${var.prefix}-management"
  location = var.location
  tags     = local.tags
}

resource "azurerm_management_lock" "management" {
  name       = "do-not-delete"
  scope      = azurerm_resource_group.management.id
  lock_level = "CanNotDelete"
  notes      = "Holds the central logs for every landing zone."
}

resource "azurerm_log_analytics_workspace" "central" {
  name                         = "log-${var.prefix}-central"
  location                     = azurerm_resource_group.management.location
  resource_group_name          = azurerm_resource_group.management.name
  sku                          = "PerGB2018"
  retention_in_days            = var.log_retention_days
  local_authentication_enabled = false
  tags                         = local.tags
}

resource "azurerm_monitor_diagnostic_setting" "workspace_audit" {
  name                       = "audit"
  target_resource_id         = azurerm_log_analytics_workspace.central.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.central.id

  enabled_log {
    category_group = "audit"
  }
}

# Long-term, low-cost copy of the activity log.
resource "azurerm_storage_account" "archive" {
  name                            = "st${substr(replace(var.prefix, "-", ""), 0, 10)}arc${local.suffix}"
  location                        = azurerm_resource_group.management.location
  resource_group_name             = azurerm_resource_group.management.name
  account_tier                    = "Standard"
  account_replication_type        = "GRS"
  min_tls_version                 = "TLS1_2"
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
  public_network_access           = "Disabled"
  https_traffic_only_enabled      = true

  blob_properties {
    delete_retention_policy {
      days = 30
    }
  }

  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
  }
  tags = local.tags
}

resource "azurerm_storage_management_policy" "archive" {
  storage_account_id = azurerm_storage_account.archive.id

  rule {
    name    = "cool-then-archive"
    enabled = true
    filters {
      blob_types = ["blockBlob", "appendBlob"]
    }
    actions {
      base_blob {
        tier_to_cool_after_days_since_modification_greater_than    = 30
        tier_to_archive_after_days_since_modification_greater_than = 180
        delete_after_days_since_modification_greater_than          = 2555
      }
    }
  }
}

resource "azurerm_log_analytics_data_export_rule" "archive" {
  name                    = "activity-to-archive"
  resource_group_name     = azurerm_resource_group.management.name
  workspace_resource_id   = azurerm_log_analytics_workspace.central.id
  destination_resource_id = azurerm_storage_account.archive.id
  table_names             = ["AzureActivity"]
  enabled                 = true
}

resource "azurerm_monitor_diagnostic_setting" "activity" {
  name                       = "to-${var.prefix}-central"
  target_resource_id         = data.azurerm_subscription.current.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.central.id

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

# ---------------------------------------------------------------- Custom policy

resource "azurerm_policy_definition" "deny_management_ports" {
  name                = "${var.prefix}-deny-mgmt-ports-from-internet"
  display_name        = "Deny SSH and RDP from the internet"
  policy_type         = "Custom"
  mode                = "All"
  management_group_id = azurerm_management_group.root.id
  metadata            = jsonencode({ category = "Network" })
  parameters          = jsonencode({ effect = { type = "String", allowedValues = ["Audit", "Deny", "Disabled"], defaultValue = "Deny" } })

  policy_rule = jsonencode({
    if = {
      allOf = [
        { field = "type", equals = "Microsoft.Network/networkSecurityGroups/securityRules" },
        { field = "Microsoft.Network/networkSecurityGroups/securityRules/access", equals = "Allow" },
        { field = "Microsoft.Network/networkSecurityGroups/securityRules/direction", equals = "Inbound" },
        { field = "Microsoft.Network/networkSecurityGroups/securityRules/destinationPortRange", in = ["22", "3389", "*"] },
        { field = "Microsoft.Network/networkSecurityGroups/securityRules/sourceAddressPrefix", in = ["*", "Internet", "0.0.0.0/0"] },
      ]
    }
    then = { effect = "[parameters('effect')]" }
  })
}

resource "azurerm_policy_definition" "require_rg_tag" {
  name                = "${var.prefix}-require-rg-tag"
  display_name        = "Resource groups must carry the ${var.required_tag} tag"
  policy_type         = "Custom"
  mode                = "All"
  management_group_id = azurerm_management_group.root.id
  metadata            = jsonencode({ category = "Tags" })
  parameters = jsonencode({
    tagName = { type = "String", defaultValue = var.required_tag }
    effect  = { type = "String", allowedValues = ["Audit", "Deny", "Disabled"], defaultValue = "Audit" }
  })

  policy_rule = jsonencode({
    if = {
      allOf = [
        { field = "type", equals = "Microsoft.Resources/subscriptions/resourceGroups" },
        { field = "[concat('tags[', parameters('tagName'), ']')]", exists = "false" },
      ]
    }
    then = { effect = "[parameters('effect')]" }
  })
}

resource "azurerm_management_group_policy_set_definition" "baseline" {
  name                = "${var.prefix}-baseline"
  display_name        = "${title(var.prefix)} security baseline"
  policy_type         = "Custom"
  management_group_id = azurerm_management_group.root.id
  parameters          = jsonencode({ effect = { type = "String", allowedValues = ["Audit", "Deny"], defaultValue = "Audit" } })

  policy_definition_group {
    name         = "network"
    display_name = "Network"
  }
  policy_definition_group {
    name         = "data"
    display_name = "Data protection"
  }

  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.deny_management_ports.id
    reference_id         = "denyManagementPorts"
    parameter_values     = jsonencode({ effect = { value = "[parameters('effect')]" } })
    policy_group_names   = ["network"]
  }
  # Secure transfer to storage accounts should be enabled.
  policy_definition_reference {
    policy_definition_id = "${local.builtin}/404c3081-a854-4457-ae30-26a93ef643f9"
    reference_id         = "storageSecureTransfer"
    parameter_values     = jsonencode({ effect = { value = "[parameters('effect')]" } })
    policy_group_names   = ["data"]
  }
  # Storage accounts should prevent shared key access.
  policy_definition_reference {
    policy_definition_id = "${local.builtin}/8c6a50c6-9ffd-4ae7-986f-5fa6111f9a54"
    reference_id         = "storageNoSharedKey"
    parameter_values     = jsonencode({ effect = { value = "[parameters('effect')]" } })
    policy_group_names   = ["data"]
  }
  # Azure SQL Database should be running TLS version 1.2 or newer.
  policy_definition_reference {
    policy_definition_id = "${local.builtin}/32e6bbec-16b6-44c2-be37-c5b672d103cf"
    reference_id         = "sqlMinTls"
    parameter_values     = jsonencode({ effect = { value = "[parameters('effect')]" } })
    policy_group_names   = ["data"]
  }
}

# ---------------------------------------------------------------- Assignments

resource "azurerm_management_group_policy_assignment" "baseline" {
  name                 = "baseline"
  display_name         = "Security baseline"
  management_group_id  = azurerm_management_group.root.id
  policy_definition_id = azurerm_management_group_policy_set_definition.baseline.id
  parameters           = jsonencode({ effect = { value = var.enforce_policy ? "Deny" : "Audit" } })
}

resource "azurerm_management_group_policy_assignment" "allowed_locations" {
  name                 = "allowed-locations"
  display_name         = "Allowed locations"
  management_group_id  = azurerm_management_group.root.id
  policy_definition_id = "${local.builtin}/e56962a6-4747-49cd-b67b-bf8b01975c4c"
  enforce              = var.enforce_policy
  parameters           = jsonencode({ listOfAllowedLocations = { value = var.allowed_locations } })

  non_compliance_message {
    content = "Use one of the regions this organisation allows: ${join(", ", var.allowed_locations)}."
  }
}

resource "azurerm_management_group_policy_assignment" "rg_tag" {
  name                 = "require-rg-tag"
  display_name         = "Resource groups must carry ${var.required_tag}"
  management_group_id  = azurerm_management_group.landing_zones.id
  policy_definition_id = azurerm_policy_definition.require_rg_tag.id
  parameters           = jsonencode({ effect = { value = var.enforce_policy ? "Deny" : "Audit" } })

  non_compliance_message {
    content = "Add a ${var.required_tag} tag so the cost can be charged back."
  }
}

# Sends every landing zone subscription's activity log to the central workspace.
resource "azurerm_management_group_policy_assignment" "activity_logs" {
  name                 = "activity-to-central"
  display_name         = "Stream activity logs to the central workspace"
  management_group_id  = azurerm_management_group.root.id
  policy_definition_id = "${local.builtin}/2465583e-4e78-4c15-b6be-a36cbc7c8b0f"
  location             = var.location
  parameters = jsonencode({
    logAnalytics = { value = azurerm_log_analytics_workspace.central.id }
    effect       = { value = "DeployIfNotExists" }
  })

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_role_assignment" "activity_logs" {
  for_each             = local.activity_dne
  scope                = azurerm_management_group.root.id
  role_definition_name = each.value
  principal_id         = azurerm_management_group_policy_assignment.activity_logs.identity[0].principal_id
}

resource "azurerm_management_group_policy_remediation" "activity_logs" {
  name                 = "activity-to-central"
  management_group_id  = azurerm_management_group.root.id
  policy_assignment_id = azurerm_management_group_policy_assignment.activity_logs.id
  depends_on           = [azurerm_role_assignment.activity_logs]
}

resource "azurerm_management_group_policy_assignment" "corp_no_public_ip" {
  name                 = "corp-no-public-ip"
  display_name         = "Corp: network interfaces should not have public IPs"
  management_group_id  = azurerm_management_group.corp.id
  policy_definition_id = "${local.builtin}/83a86a26-fd1f-447c-b59d-e51f44264114"
  enforce              = var.enforce_policy
}

resource "azurerm_management_group_policy_assignment" "identity_no_public_ip" {
  name                 = "identity-no-public-ip"
  display_name         = "Identity: network interfaces should not have public IPs"
  management_group_id  = azurerm_management_group.identity.id
  policy_definition_id = "${local.builtin}/83a86a26-fd1f-447c-b59d-e51f44264114"
  enforce              = var.enforce_policy
}

resource "azurerm_management_group_policy_assignment" "online_waf" {
  name                 = "online-appgw-waf"
  display_name         = "Online: Application Gateway must use WAF"
  management_group_id  = azurerm_management_group.online.id
  policy_definition_id = "${local.builtin}/564feb30-bf6a-4854-b4bb-0d2d2d1e6c66"
  enforce              = var.enforce_policy
}

resource "azurerm_management_group_policy_assignment" "sandbox_no_peering" {
  name                 = "sandbox-blocked-types"
  display_name         = "Sandbox: no gateways, peering or expensive types"
  management_group_id  = azurerm_management_group.sandbox.id
  policy_definition_id = "${local.builtin}/6c112d4e-5bc7-47ae-a041-ea2d9dccd749"
  enforce              = true
  parameters = jsonencode({ listOfResourceTypesNotAllowed = { value = [
    "Microsoft.Network/virtualNetworks/virtualNetworkPeerings",
    "Microsoft.Network/virtualNetworkGateways",
    "Microsoft.Network/expressRouteCircuits",
    "Microsoft.Network/azureFirewalls",
    "Microsoft.Sql/managedInstances",
  ] } })
}

resource "azurerm_management_group_policy_assignment" "decommissioned_freeze" {
  name                 = "decommissioned-freeze"
  display_name         = "Decommissioned: no new resources"
  management_group_id  = azurerm_management_group.decommissioned.id
  policy_definition_id = "${local.builtin}/a08ec900-254a-4555-9bf5-e42af04b5c5c"
  enforce              = true
  parameters           = jsonencode({ listOfResourceTypesAllowed = { value = ["Microsoft.Resources/resourceGroups"] } })
}

# ---------------------------------------------------------------- Access

resource "azurerm_role_definition" "app_owner" {
  name        = "${var.prefix} landing zone application owner"
  scope       = azurerm_management_group.landing_zones.id
  description = "Contributor, but cannot change networking, policy or role assignments."

  permissions {
    actions = ["*"]
    not_actions = [
      "Microsoft.Authorization/*/write",
      "Microsoft.Authorization/*/delete",
      "Microsoft.Network/virtualNetworks/virtualNetworkPeerings/*",
      "Microsoft.Network/routeTables/*/write",
      "Microsoft.Network/virtualNetworkGateways/*",
      "Microsoft.Network/expressRouteCircuits/*",
    ]
  }
  assignable_scopes = [azurerm_management_group.landing_zones.id]
}

resource "azurerm_role_assignment" "platform_admins" {
  count                = var.platform_admins_group_id == "" ? 0 : 1
  scope                = azurerm_management_group.root.id
  role_definition_name = "Owner"
  principal_id         = var.platform_admins_group_id
  principal_type       = "Group"
}

resource "azurerm_role_assignment" "security_readers" {
  count                = var.security_readers_group_id == "" ? 0 : 1
  scope                = azurerm_management_group.root.id
  role_definition_name = "Security Reader"
  principal_id         = var.security_readers_group_id
  principal_type       = "Group"
}

# ---------------------------------------------------------------- Budgets and alerts

resource "azurerm_consumption_budget_management_group" "landing_zones" {
  name                = "${var.prefix}-landing-zones"
  management_group_id = azurerm_management_group.landing_zones.id
  amount              = var.monthly_budget
  time_grain          = "Monthly"

  time_period {
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp())
  }

  notification {
    enabled        = length(var.budget_emails) > 0
    threshold      = 80
    operator       = "GreaterThan"
    contact_emails = var.budget_emails
  }

  notification {
    enabled        = length(var.budget_emails) > 0
    threshold      = 100
    threshold_type = "Forecasted"
    operator       = "GreaterThan"
    contact_emails = var.budget_emails
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}

resource "azurerm_consumption_budget_subscription" "placed" {
  for_each        = local.placed
  name            = "${var.prefix}-${each.key}"
  subscription_id = "/subscriptions/${each.value}"
  amount          = var.subscription_budget
  time_grain      = "Monthly"

  time_period {
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp())
  }

  notification {
    enabled        = true
    threshold      = 80
    operator       = "GreaterThan"
    contact_roles  = ["Owner", "Contributor"]
    contact_emails = var.budget_emails
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}

resource "azurerm_monitor_action_group" "platform" {
  name                = "ag-${var.prefix}-platform"
  resource_group_name = azurerm_resource_group.management.name
  short_name          = "platform"

  dynamic "email_receiver" {
    for_each = toset(var.budget_emails)
    content {
      name                    = replace(email_receiver.value, "/[^a-zA-Z0-9]/", "-")
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }
  tags = local.tags
}

resource "azurerm_monitor_activity_log_alert" "policy_assignment_deleted" {
  name                = "alert-${var.prefix}-policy-assignment-deleted"
  resource_group_name = azurerm_resource_group.management.name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "A policy assignment was deleted in the management subscription."

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Authorization/policyAssignments/delete"
  }

  action {
    action_group_id = azurerm_monitor_action_group.platform.id
  }
  tags = local.tags
}

resource "azurerm_monitor_activity_log_alert" "lock_deleted" {
  name                = "alert-${var.prefix}-lock-deleted"
  resource_group_name = azurerm_resource_group.management.name
  location            = "global"
  scopes              = [data.azurerm_subscription.current.id]
  description         = "A resource lock was removed in the management subscription."

  criteria {
    category       = "Administrative"
    operation_name = "Microsoft.Authorization/locks/delete"
  }

  action {
    action_group_id = azurerm_monitor_action_group.platform.id
  }
  tags = local.tags
}
