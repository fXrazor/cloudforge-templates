provider "azurerm" {
  features {}
}

data "azurerm_client_config" "current" {}
data "azurerm_subscription" "current" {}

locals {
  tags = { platform = "security-operations", managed-by = "cloudforge" }
  # Roles the agent-deployment policies need to install the agent and link machines to the rule.
  agent_policy_roles = toset(["Virtual Machine Contributor", "Azure Connected Machine Resource Administrator", "Monitoring Contributor", "Log Analytics Contributor"])
}

# ---------------------------------------------------------------- Workspace and Sentinel

resource "azurerm_resource_group" "soc" {
  name     = "rg-${var.prefix}-soc"
  location = var.location
  tags     = local.tags
}

resource "azurerm_log_analytics_workspace" "soc" {
  name                         = "log-${var.prefix}-soc"
  location                     = azurerm_resource_group.soc.location
  resource_group_name          = azurerm_resource_group.soc.name
  sku                          = "PerGB2018"
  retention_in_days            = var.retention_days
  daily_quota_gb               = var.daily_quota_gb
  local_authentication_enabled = false
  tags                         = local.tags
}

resource "azurerm_sentinel_log_analytics_workspace_onboarding" "soc" {
  workspace_id = azurerm_log_analytics_workspace.soc.id
}

# Audits who queried or changed the workspace itself.
resource "azurerm_monitor_diagnostic_setting" "workspace_audit" {
  name                       = "soc-audit"
  target_resource_id         = azurerm_log_analytics_workspace.soc.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.soc.id

  enabled_log {
    category_group = "audit"
  }
}

resource "azurerm_monitor_diagnostic_setting" "activity" {
  name                       = "to-${var.prefix}-soc"
  target_resource_id         = data.azurerm_subscription.current.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.soc.id

  enabled_log {
    category = "Administrative"
  }
  enabled_log {
    category = "Security"
  }
  enabled_log {
    category = "Policy"
  }
  enabled_log {
    category = "Alert"
  }
}

# ---------------------------------------------------------------- Data connectors

resource "azurerm_sentinel_data_connector_microsoft_threat_intelligence" "ti" {
  name                                         = "microsoft-threat-intelligence"
  log_analytics_workspace_id                   = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  microsoft_emerging_threat_feed_lookback_date = "1970-01-01T00:00:00Z"
}

resource "azurerm_sentinel_data_connector_azure_security_center" "defender" {
  name                       = "defender-for-cloud"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  subscription_id            = data.azurerm_subscription.current.subscription_id
}

resource "azurerm_sentinel_data_connector_azure_active_directory" "entra" {
  count                      = var.enable_entra_connector ? 1 : 0
  name                       = "entra-id"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  tenant_id                  = data.azurerm_client_config.current.tenant_id
}

# ---------------------------------------------------------------- Agent data collection

resource "azurerm_monitor_data_collection_endpoint" "soc" {
  name                = "dce-${var.prefix}-soc"
  location            = azurerm_resource_group.soc.location
  resource_group_name = azurerm_resource_group.soc.name
  tags                = local.tags
}

resource "azurerm_monitor_data_collection_rule" "windows_security" {
  name                        = "dcr-${var.prefix}-windows-security"
  location                    = azurerm_resource_group.soc.location
  resource_group_name         = azurerm_resource_group.soc.name
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.soc.id
  kind                        = "Windows"

  destinations {
    log_analytics {
      name                  = "soc"
      workspace_resource_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
    }
  }

  data_flow {
    streams      = ["Microsoft-SecurityEvent"]
    destinations = ["soc"]
  }

  data_sources {
    # The "Common" event set Microsoft recommends for Sentinel.
    windows_event_log {
      name    = "security-common"
      streams = ["Microsoft-SecurityEvent"]
      x_path_queries = [
        "Security!*[System[(EventID=1102 or EventID=4624 or EventID=4625 or EventID=4648 or EventID=4672 or EventID=4688 or EventID=4720 or EventID=4728 or EventID=4732 or EventID=4740 or EventID=4756)]]",
      ]
    }
  }
  tags = local.tags
}

resource "azurerm_monitor_data_collection_rule" "linux_syslog" {
  name                        = "dcr-${var.prefix}-linux-syslog"
  location                    = azurerm_resource_group.soc.location
  resource_group_name         = azurerm_resource_group.soc.name
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.soc.id
  kind                        = "Linux"

  destinations {
    log_analytics {
      name                  = "soc"
      workspace_resource_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
    }
  }

  data_flow {
    streams      = ["Microsoft-Syslog"]
    destinations = ["soc"]
  }

  data_sources {
    syslog {
      name           = "auth"
      streams        = ["Microsoft-Syslog"]
      facility_names = ["auth", "authpriv", "daemon", "kern"]
      log_levels     = ["Notice", "Warning", "Error", "Critical", "Alert", "Emergency"]
    }
  }
  tags = local.tags
}

# ---------------------------------------------------------------- Governance: agent everywhere

resource "azurerm_subscription_policy_assignment" "windows_agent" {
  count                = var.deploy_agent_policy ? 1 : 0
  name                 = "${var.prefix}-ama-windows"
  display_name         = "Install Azure Monitor Agent on Windows and send security events to the SOC"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policySetDefinitions/9575b8b7-78ab-4281-b53b-d3c1ace2260b"
  location             = var.location
  parameters           = jsonencode({ dcrResourceId = { value = azurerm_monitor_data_collection_rule.windows_security.id } })

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_subscription_policy_assignment" "linux_agent" {
  count                = var.deploy_agent_policy ? 1 : 0
  name                 = "${var.prefix}-ama-linux"
  display_name         = "Install Azure Monitor Agent on Linux and send syslog to the SOC"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = "/providers/Microsoft.Authorization/policySetDefinitions/118f04da-0375-44d1-84e3-0fd9e1849403"
  location             = var.location
  parameters           = jsonencode({ dcrResourceId = { value = azurerm_monitor_data_collection_rule.linux_syslog.id } })

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_role_assignment" "windows_agent" {
  for_each             = var.deploy_agent_policy ? local.agent_policy_roles : toset([])
  scope                = data.azurerm_subscription.current.id
  role_definition_name = each.value
  principal_id         = azurerm_subscription_policy_assignment.windows_agent[0].identity[0].principal_id
}

resource "azurerm_role_assignment" "linux_agent" {
  for_each             = var.deploy_agent_policy ? local.agent_policy_roles : toset([])
  scope                = data.azurerm_subscription.current.id
  role_definition_name = each.value
  principal_id         = azurerm_subscription_policy_assignment.linux_agent[0].identity[0].principal_id
}

# Fixes machines that existed before the assignment.
resource "azurerm_subscription_policy_remediation" "windows_agent" {
  count                = var.deploy_agent_policy ? 1 : 0
  name                 = "${var.prefix}-ama-windows"
  subscription_id      = data.azurerm_subscription.current.id
  policy_assignment_id = azurerm_subscription_policy_assignment.windows_agent[0].id
  depends_on           = [azurerm_role_assignment.windows_agent]
}

resource "azurerm_subscription_policy_remediation" "linux_agent" {
  count                = var.deploy_agent_policy ? 1 : 0
  name                 = "${var.prefix}-ama-linux"
  subscription_id      = data.azurerm_subscription.current.id
  policy_assignment_id = azurerm_subscription_policy_assignment.linux_agent[0].id
  depends_on           = [azurerm_role_assignment.linux_agent]
}

# ---------------------------------------------------------------- Defender for Cloud

resource "azurerm_security_center_subscription_pricing" "plans" {
  for_each      = toset(var.defender_plans)
  tier          = "Standard"
  resource_type = each.value
}

resource "azurerm_security_center_contact" "soc" {
  count               = var.security_contact_email == "" ? 0 : 1
  name                = "default"
  email               = var.security_contact_email
  alert_notifications = true
  alerts_to_admins    = true
}

# ---------------------------------------------------------------- Watchlists

resource "azurerm_sentinel_watchlist" "trusted_ips" {
  name                       = "trusted-ip-ranges"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Trusted IP ranges"
  item_search_key            = "Range"
  description                = "Office and VPN ranges. Sign-in rules ignore activity from these."
}

resource "azurerm_sentinel_watchlist_item" "trusted_ips" {
  for_each     = toset(var.trusted_ip_ranges)
  watchlist_id = azurerm_sentinel_watchlist.trusted_ips.id
  properties   = { Range = each.value }
}

resource "azurerm_sentinel_watchlist" "vip_accounts" {
  name                       = "vip-accounts"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "VIP accounts"
  item_search_key            = "UserPrincipalName"
  description                = "High-value accounts. Incidents involving them are raised to High."
}

resource "azurerm_sentinel_watchlist_item" "vip_accounts" {
  for_each     = toset(var.vip_accounts)
  watchlist_id = azurerm_sentinel_watchlist.vip_accounts.id
  properties   = { UserPrincipalName = each.value }
}

# ---------------------------------------------------------------- Built-in detections

resource "azurerm_sentinel_alert_rule_fusion" "multistage" {
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  alert_rule_template_guid   = "f71aba3d-28fb-450b-b192-4e76a83015c8"
}

resource "azurerm_sentinel_alert_rule_ms_security_incident" "defender" {
  name                       = "defender-for-cloud-incidents"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Create incidents from Defender for Cloud alerts"
  product_filter             = "Azure Security Center"
  severity_filter            = ["High", "Medium"]
}

# ---------------------------------------------------------------- Scheduled detections (KQL)

resource "azurerm_sentinel_alert_rule_scheduled" "owner_role_assigned" {
  name                       = "owner-role-assigned"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Owner or User Access Administrator role assigned"
  severity                   = "High"
  tactics                    = ["PrivilegeEscalation", "Persistence"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    AzureActivity
    | where OperationNameValue =~ "Microsoft.Authorization/roleAssignments/write" and ActivityStatusValue =~ "Success"
    | extend RoleId = tostring(parse_json(tostring(parse_json(Properties).requestbody)).Properties.RoleDefinitionId)
    | where RoleId has_any ("8e3af657-a8ff-443c-a75c-2fe8c4bcb635", "18d7d88d-d35e-4fb5-a5c3-7773c20a72d9")
    | project TimeGenerated, Caller, CallerIpAddress, ResourceId = _ResourceId, RoleId
  KQL

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "FullName"
      column_name = "Caller"
    }
  }
  entity_mapping {
    entity_type = "IP"
    field_mapping {
      identifier  = "Address"
      column_name = "CallerIpAddress"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "mass_delete" {
  name                       = "mass-resource-deletion"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Many resources deleted by one caller"
  severity                   = "Medium"
  tactics                    = ["Impact"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    AzureActivity
    | where OperationNameValue endswith "/delete" and ActivityStatusValue =~ "Success"
    | summarize Deleted = dcount(_ResourceId), Resources = make_set(_ResourceId, 20) by Caller, CallerIpAddress
    | where Deleted >= 10
  KQL

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "FullName"
      column_name = "Caller"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "diagnostics_removed" {
  name                       = "diagnostic-setting-removed"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Diagnostic setting deleted (logging turned off)"
  severity                   = "Medium"
  tactics                    = ["DefenseEvasion"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    AzureActivity
    | where OperationNameValue =~ "Microsoft.Insights/diagnosticSettings/delete" and ActivityStatusValue =~ "Success"
    | project TimeGenerated, Caller, CallerIpAddress, ResourceId = _ResourceId
  KQL

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "FullName"
      column_name = "Caller"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "policy_exemption" {
  name                       = "policy-exemption-created"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Policy exemption or assignment deleted"
  severity                   = "Low"
  tactics                    = ["DefenseEvasion"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    AzureActivity
    | where OperationNameValue in~ ("Microsoft.Authorization/policyExemptions/write", "Microsoft.Authorization/policyAssignments/delete")
    | where ActivityStatusValue =~ "Success"
    | project TimeGenerated, Caller, CallerIpAddress, OperationNameValue, ResourceId = _ResourceId
  KQL

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "FullName"
      column_name = "Caller"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "key_vault_purge" {
  name                       = "key-vault-secret-purge"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Key Vault deleted or access policy widened"
  severity                   = "High"
  tactics                    = ["Impact", "CredentialAccess"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    AzureActivity
    | where OperationNameValue in~ ("Microsoft.KeyVault/vaults/delete", "Microsoft.KeyVault/vaults/accessPolicies/write")
    | where ActivityStatusValue =~ "Success"
    | project TimeGenerated, Caller, CallerIpAddress, OperationNameValue, ResourceId = _ResourceId
  KQL

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "FullName"
      column_name = "Caller"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "nsg_open_to_internet" {
  name                       = "nsg-rule-open-to-internet"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Network security rule opened to the internet"
  severity                   = "Medium"
  tactics                    = ["InitialAccess"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    AzureActivity
    | where OperationNameValue =~ "Microsoft.Network/networkSecurityGroups/securityRules/write" and ActivityStatusValue =~ "Success"
    | extend Rule = parse_json(tostring(parse_json(Properties).requestbody)).properties
    | where tostring(Rule.access) =~ "Allow" and tostring(Rule.direction) =~ "Inbound"
    | where tostring(Rule.sourceAddressPrefix) in ("*", "0.0.0.0/0", "Internet")
    | project TimeGenerated, Caller, CallerIpAddress, ResourceId = _ResourceId, Port = tostring(Rule.destinationPortRange)
  KQL

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "FullName"
      column_name = "Caller"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "windows_log_cleared" {
  name                       = "windows-security-log-cleared"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Windows security log cleared"
  severity                   = "High"
  tactics                    = ["DefenseEvasion"]
  query_frequency            = "PT15M"
  query_period               = "PT15M"
  query                      = <<-KQL
    SecurityEvent
    | where EventID == 1102
    | project TimeGenerated, Computer, Account, SubjectUserName
  KQL

  entity_mapping {
    entity_type = "Host"
    field_mapping {
      identifier  = "HostName"
      column_name = "Computer"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "windows_brute_force" {
  name                       = "windows-brute-force"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Many failed Windows sign-ins followed by a success"
  severity                   = "Medium"
  tactics                    = ["CredentialAccess"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    let trusted = _GetWatchlist("trusted-ip-ranges") | project Range;
    SecurityEvent
    | where EventID in (4625, 4624)
    | where not(ipv4_is_in_any_range(IpAddress, toscalar(trusted | summarize make_list(Range))))
    | summarize Failed = countif(EventID == 4625), Succeeded = countif(EventID == 4624) by TargetAccount, IpAddress, Computer
    | where Failed >= 20 and Succeeded > 0
  KQL

  entity_mapping {
    entity_type = "Account"
    field_mapping {
      identifier  = "FullName"
      column_name = "TargetAccount"
    }
  }
  entity_mapping {
    entity_type = "IP"
    field_mapping {
      identifier  = "Address"
      column_name = "IpAddress"
    }
  }
}

resource "azurerm_sentinel_alert_rule_scheduled" "linux_sudo_failures" {
  name                       = "linux-sudo-failures"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Repeated failed sudo on Linux"
  severity                   = "Low"
  tactics                    = ["PrivilegeEscalation"]
  query_frequency            = "PT1H"
  query_period               = "PT1H"
  query                      = <<-KQL
    Syslog
    | where Facility in ("auth", "authpriv") and SyslogMessage has "sudo" and SyslogMessage has "incorrect password"
    | summarize Attempts = count() by Computer, HostIP
    | where Attempts >= 5
  KQL

  entity_mapping {
    entity_type = "Host"
    field_mapping {
      identifier  = "HostName"
      column_name = "Computer"
    }
  }
}

# ---------------------------------------------------------------- Hunting queries

resource "azurerm_log_analytics_saved_search" "new_callers" {
  name                       = "hunt-new-azure-callers"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.soc.id
  category                   = "Hunting Queries"
  display_name               = "Callers seen for the first time this week"
  query                      = "let known = AzureActivity | where TimeGenerated between (ago(30d) .. ago(7d)) | distinct Caller; AzureActivity | where TimeGenerated > ago(7d) | where Caller !in (known) | summarize Operations = count(), First = min(TimeGenerated) by Caller, CallerIpAddress"
  tags                       = { tactics = "InitialAccess" }
}

resource "azurerm_log_analytics_saved_search" "rare_operations" {
  name                       = "hunt-rare-operations"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.soc.id
  category                   = "Hunting Queries"
  display_name               = "Rarely used management operations"
  query                      = "AzureActivity | where TimeGenerated > ago(14d) | summarize Count = count(), Callers = make_set(Caller, 10) by OperationNameValue | where Count < 3 | order by Count asc"
  tags                       = { tactics = "Discovery" }
}

resource "azurerm_log_analytics_saved_search" "vip_activity" {
  name                       = "hunt-vip-activity"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.soc.id
  category                   = "Hunting Queries"
  display_name               = "Management activity by VIP accounts"
  query                      = "let vip = _GetWatchlist('vip-accounts') | project UserPrincipalName; AzureActivity | where TimeGenerated > ago(7d) | where Caller in~ (vip) | summarize Operations = count() by Caller, OperationNameValue"
  tags                       = { tactics = "Collection" }
}

# ---------------------------------------------------------------- Incident handling

resource "azurerm_sentinel_automation_rule" "triage_high" {
  name                       = "8a2e6b52-1f0c-4c7c-9b5b-6f1e1b7f0a01"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Label new high-severity incidents for triage"
  order                      = 1
  triggers_on                = "Incidents"
  triggers_when              = "Created"
  condition_json = jsonencode([{
    conditionType = "Property"
    conditionProperties = {
      propertyName   = "IncidentSeverity"
      operator       = "Equals"
      propertyValues = ["High"]
    }
  }])

  action_incident {
    order  = 1
    status = "Active"
    labels = ["needs-triage"]
  }
}

resource "azurerm_sentinel_automation_rule" "raise_vip" {
  name                       = "8a2e6b52-1f0c-4c7c-9b5b-6f1e1b7f0a02"
  log_analytics_workspace_id = azurerm_sentinel_log_analytics_workspace_onboarding.soc.workspace_id
  display_name               = "Raise incidents on VIP accounts to High"
  order                      = 2
  triggers_on                = "Incidents"
  triggers_when              = "Created"
  condition_json = jsonencode([{
    conditionType = "Property"
    conditionProperties = {
      propertyName   = "AccountName"
      operator       = "Equals"
      propertyValues = length(var.vip_accounts) > 0 ? [for upn in var.vip_accounts : split("@", upn)[0]] : ["no-vip-configured"]
    }
  }])

  action_incident {
    order    = 1
    severity = "High"
    labels   = ["vip"]
  }
}

resource "azurerm_application_insights_workbook" "soc_overview" {
  name                = "6b1d6c1e-2c62-4a9c-8f1e-1c3b7c0d5a10"
  resource_group_name = azurerm_resource_group.soc.name
  location            = azurerm_resource_group.soc.location
  display_name        = "${var.prefix} SOC overview"
  source_id           = lower(azurerm_log_analytics_workspace.soc.id)
  category            = "sentinel"
  data_json = jsonencode({
    version = "Notebook/1.0"
    items = [
      { type = 1, name = "intro", content = { json = "## Incidents and data flowing into this workspace" } },
      { type = 3, name = "incidents", content = { version = "KqlItem/1.0", queryType = 0, resourceType = "microsoft.operationalinsights/workspaces", visualization = "barchart", query = "SecurityIncident | where TimeGenerated > ago(30d) | summarize arg_max(TimeGenerated, *) by IncidentNumber | summarize count() by bin(CreatedTime, 1d), Severity" } },
      { type = 3, name = "ingestion", content = { version = "KqlItem/1.0", queryType = 0, resourceType = "microsoft.operationalinsights/workspaces", visualization = "table", query = "Usage | where TimeGenerated > ago(7d) | summarize GB = sum(Quantity) / 1000 by DataType | order by GB desc" } },
    ]
  })
  tags = local.tags
}

# ---------------------------------------------------------------- Health of the SOC itself

resource "azurerm_monitor_action_group" "soc" {
  name                = "ag-${var.prefix}-soc"
  resource_group_name = azurerm_resource_group.soc.name
  short_name          = "soc"

  dynamic "email_receiver" {
    for_each = var.security_contact_email == "" ? [] : [var.security_contact_email]
    content {
      name                    = "soc"
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }
  tags = local.tags
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "ingestion_stopped" {
  name                 = "alert-${var.prefix}-soc-no-activity"
  resource_group_name  = azurerm_resource_group.soc.name
  location             = azurerm_resource_group.soc.location
  description          = "No subscription activity reached the SOC workspace for six hours, so detections may be blind."
  severity             = 1
  scopes               = [azurerm_log_analytics_workspace.soc.id]
  evaluation_frequency = "PT1H"
  window_duration      = "PT6H"

  criteria {
    query                   = "AzureActivity | summarize Count = count()"
    time_aggregation_method = "Total"
    metric_measure_column   = "Count"
    operator                = "LessThanOrEqual"
    threshold               = 0
  }

  action {
    action_groups = [azurerm_monitor_action_group.soc.id]
  }
  tags = local.tags
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "ingestion_spike" {
  name                 = "alert-${var.prefix}-soc-ingestion-spike"
  resource_group_name  = azurerm_resource_group.soc.name
  location             = azurerm_resource_group.soc.location
  description          = "More than 10 GB ingested in a day. Check the Usage table before the bill does."
  severity             = 3
  scopes               = [azurerm_log_analytics_workspace.soc.id]
  evaluation_frequency = "PT6H"
  window_duration      = "P1D"

  criteria {
    query                   = "Usage | where IsBillable | summarize GB = sum(Quantity) / 1000"
    time_aggregation_method = "Total"
    metric_measure_column   = "GB"
    operator                = "GreaterThan"
    threshold               = 10
  }

  action {
    action_groups = [azurerm_monitor_action_group.soc.id]
  }
  tags = local.tags
}

resource "azurerm_resource_group_policy_assignment" "workspace_no_local_auth" {
  name                 = "law-no-local-auth"
  display_name         = "Log Analytics workspaces should block non-Entra authentication"
  resource_group_id    = azurerm_resource_group.soc.id
  policy_definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e15effd4-2278-4c65-a0da-4d6f6d1890e2"
  enforce              = false
}
