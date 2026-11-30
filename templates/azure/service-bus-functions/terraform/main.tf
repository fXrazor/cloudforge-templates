resource "azurerm_resource_group" "main" {
  name     = "rg-${var.prefix}-events"
  location = var.location
}

resource "azurerm_log_analytics_workspace" "main" {
  name                = "log-${var.prefix}-events"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

resource "azurerm_application_insights" "main" {
  name                = "appi-${var.prefix}-events"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  workspace_id        = azurerm_log_analytics_workspace.main.id
  application_type    = "web"
}

resource "azurerm_servicebus_namespace" "main" {
  name                          = var.namespace_name
  location                      = azurerm_resource_group.main.location
  resource_group_name           = azurerm_resource_group.main.name
  sku                           = "Standard"
  local_auth_enabled            = false
  minimum_tls_version           = "1.2"
  public_network_access_enabled = true
}

resource "azurerm_servicebus_queue" "work" {
  name                                    = var.queue_name
  namespace_id                            = azurerm_servicebus_namespace.main.id
  max_delivery_count                      = var.max_delivery_count
  dead_lettering_on_message_expiration    = true
  default_message_ttl                     = "P7D"
  lock_duration                           = "PT1M"
  requires_duplicate_detection            = true
  duplicate_detection_history_time_window = "PT10M"
}

resource "azurerm_monitor_diagnostic_setting" "servicebus" {
  name                       = "logs"
  target_resource_id         = azurerm_servicebus_namespace.main.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id

  enabled_log {
    category_group = "allLogs"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}

resource "azurerm_storage_account" "functions" {
  name                            = var.storage_account_name
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  account_tier                    = "Standard"
  account_replication_type        = "ZRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
}

resource "azurerm_storage_container" "deployments" {
  name                  = "deployments"
  storage_account_id    = azurerm_storage_account.functions.id
  container_access_type = "private"
}

resource "azurerm_service_plan" "main" {
  name                = "asp-${var.prefix}-events"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = "FC1"
}

resource "azurerm_function_app_flex_consumption" "worker" {
  name                        = "func-${var.prefix}-worker-${substr(sha256(azurerm_resource_group.main.id), 0, 6)}"
  resource_group_name         = azurerm_resource_group.main.name
  location                    = azurerm_resource_group.main.location
  service_plan_id             = azurerm_service_plan.main.id
  storage_container_type      = "blobContainer"
  storage_container_endpoint  = "${azurerm_storage_account.functions.primary_blob_endpoint}${azurerm_storage_container.deployments.name}"
  storage_authentication_type = "SystemAssignedIdentity"
  runtime_name                = "python"
  runtime_version             = "3.12"
  maximum_instance_count      = var.maximum_instances
  instance_memory_in_mb       = 2048
  https_only                  = true

  identity {
    type = "SystemAssigned"
  }

  # Identity-based connections: the trigger reads SERVICEBUS__fullyQualifiedNamespace.
  app_settings = {
    AzureWebJobsStorage__accountName    = azurerm_storage_account.functions.name
    SERVICEBUS__fullyQualifiedNamespace = "${azurerm_servicebus_namespace.main.name}.servicebus.windows.net"
    SERVICEBUS_QUEUE                    = azurerm_servicebus_queue.work.name
  }

  site_config {
    application_insights_connection_string = azurerm_application_insights.main.connection_string
  }
}

resource "azurerm_role_assignment" "worker_storage" {
  scope                = azurerm_storage_account.functions.id
  role_definition_name = "Storage Blob Data Owner"
  principal_id         = azurerm_function_app_flex_consumption.worker.identity[0].principal_id
}

resource "azurerm_role_assignment" "worker_receive" {
  scope                = azurerm_servicebus_queue.work.id
  role_definition_name = "Azure Service Bus Data Receiver"
  principal_id         = azurerm_function_app_flex_consumption.worker.identity[0].principal_id
}

# Producers get their own identity that can only send to this queue.
resource "azurerm_user_assigned_identity" "producer" {
  name                = "id-${var.prefix}-producer"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
}

resource "azurerm_role_assignment" "producer_send" {
  scope                = azurerm_servicebus_queue.work.id
  role_definition_name = "Azure Service Bus Data Sender"
  principal_id         = azurerm_user_assigned_identity.producer.principal_id
}

resource "azurerm_monitor_action_group" "ops" {
  name                = "ag-${var.prefix}-events"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = "events"

  dynamic "email_receiver" {
    for_each = var.alert_email == "" ? [] : [var.alert_email]
    content {
      name          = "operator"
      email_address = email_receiver.value
    }
  }
}

resource "azurerm_monitor_metric_alert" "dead_letters" {
  name                = "${var.prefix}-dead-letters"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_servicebus_namespace.main.id]
  description         = "Messages are landing in the dead-letter queue."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.ServiceBus/namespaces"
    metric_name      = "DeadletteredMessages"
    aggregation      = "Maximum"
    operator         = "GreaterThan"
    threshold        = 0

    dimension {
      name     = "EntityName"
      operator = "Include"
      values   = [azurerm_servicebus_queue.work.name]
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.ops.id
  }
}

resource "azurerm_monitor_metric_alert" "backlog" {
  name                = "${var.prefix}-backlog"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_servicebus_namespace.main.id]
  description         = "Active messages are building up faster than the worker processes them."
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT30M"

  criteria {
    metric_namespace = "Microsoft.ServiceBus/namespaces"
    metric_name      = "ActiveMessages"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 1000

    dimension {
      name     = "EntityName"
      operator = "Include"
      values   = [azurerm_servicebus_queue.work.name]
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.ops.id
  }
}
