locals {
  colours = toset(["blue", "green"])
  images  = { blue = var.blue_image, green = var.green_image }
  base    = { "app.kubernetes.io/name" = var.app_name }
}

resource "kubernetes_namespace_v1" "app" {
  metadata {
    name = var.namespace
    labels = {
      "pod-security.kubernetes.io/enforce" = "restricted"
    }
  }
}

resource "kubernetes_resource_quota_v1" "app" {
  metadata {
    name      = "release-quota"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"    = "8"
      "requests.memory" = "8Gi"
      "pods"            = "60"
    }
  }
}

resource "kubernetes_service_account_v1" "app" {
  metadata {
    name      = var.app_name
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  automount_service_account_token = false
}

resource "kubernetes_config_map_v1" "app" {
  for_each = local.colours
  metadata {
    name      = "${var.app_name}-${each.key}"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  data = {
    RELEASE_COLOUR = each.key
  }
}

resource "kubernetes_deployment_v1" "release" {
  for_each = local.colours

  metadata {
    name      = "${var.app_name}-${each.key}"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
    labels    = merge(local.base, { colour = each.key })
  }

  spec {
    replicas = var.replicas

    selector {
      match_labels = merge(local.base, { colour = each.key })
    }

    strategy {
      type = "RollingUpdate"
      rolling_update {
        max_surge       = "25%"
        max_unavailable = "0"
      }
    }

    template {
      metadata {
        labels = merge(local.base, { colour = each.key })
      }

      spec {
        service_account_name = kubernetes_service_account_v1.app.metadata[0].name

        security_context {
          run_as_non_root = true
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        topology_spread_constraint {
          max_skew           = 1
          topology_key       = "topology.kubernetes.io/zone"
          when_unsatisfiable = "ScheduleAnyway"
          label_selector {
            match_labels = merge(local.base, { colour = each.key })
          }
        }

        container {
          name  = "web"
          image = local.images[each.key]

          port {
            container_port = 8080
          }

          env_from {
            config_map_ref {
              name = kubernetes_config_map_v1.app[each.key].metadata[0].name
            }
          }

          readiness_probe {
            http_get {
              path = "/"
              port = 8080
            }
            period_seconds = 5
          }

          liveness_probe {
            http_get {
              path = "/"
              port = 8080
            }
            initial_delay_seconds = 10
          }

          resources {
            requests = { cpu = "100m", memory = "128Mi" }
            limits   = { cpu = "500m", memory = "256Mi" }
          }

          security_context {
            allow_privilege_escalation = false
            read_only_root_filesystem  = true
            capabilities {
              drop = ["ALL"]
            }
          }

          volume_mount {
            name       = "tmp"
            mount_path = "/tmp"
          }
        }

        volume {
          name = "tmp"
          empty_dir {}
        }
      }
    }
  }
}

# One service per release, for smoke tests before switching.
resource "kubernetes_service_v1" "release" {
  for_each = local.colours
  metadata {
    name      = "${var.app_name}-${each.key}"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  spec {
    selector = merge(local.base, { colour = each.key })
    port {
      port        = 80
      target_port = 8080
    }
  }
}

# The live service: changing live_colour moves all traffic in one step, and back again.
resource "kubernetes_service_v1" "live" {
  metadata {
    name      = var.app_name
    namespace = kubernetes_namespace_v1.app.metadata[0].name
    annotations = {
      "cloudforge.io/live-colour" = var.live_colour
    }
  }
  spec {
    selector = merge(local.base, { colour = var.live_colour })
    port {
      port        = 80
      target_port = 8080
    }
  }
}

resource "kubernetes_ingress_v1" "live" {
  metadata {
    name      = var.app_name
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  spec {
    ingress_class_name = var.ingress_class

    dynamic "tls" {
      for_each = var.tls_secret_name == "" ? [] : [var.tls_secret_name]
      content {
        hosts       = [var.hostname]
        secret_name = tls.value
      }
    }

    rule {
      host = var.hostname
      http {
        path {
          path      = "/"
          path_type = "Prefix"
          backend {
            service {
              name = kubernetes_service_v1.live.metadata[0].name
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }
}

resource "kubernetes_horizontal_pod_autoscaler_v2" "release" {
  for_each = local.colours
  metadata {
    name      = "${var.app_name}-${each.key}"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  spec {
    min_replicas = var.replicas
    max_replicas = var.replicas * 5

    scale_target_ref {
      api_version = "apps/v1"
      kind        = "Deployment"
      name        = kubernetes_deployment_v1.release[each.key].metadata[0].name
    }

    metric {
      type = "Resource"
      resource {
        name = "cpu"
        target {
          type                = "Utilization"
          average_utilization = 70
        }
      }
    }
  }
}

resource "kubernetes_pod_disruption_budget_v1" "release" {
  for_each = local.colours
  metadata {
    name      = "${var.app_name}-${each.key}"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  spec {
    min_available = "50%"
    selector {
      match_labels = merge(local.base, { colour = each.key })
    }
  }
}

resource "kubernetes_network_policy_v1" "default_deny" {
  metadata {
    name      = "default-deny-ingress"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Ingress"]
  }
}

resource "kubernetes_network_policy_v1" "from_ingress" {
  metadata {
    name      = "allow-from-ingress-controller"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = local.base
    }
    policy_types = ["Ingress"]
    ingress {
      from {
        namespace_selector {
          match_expressions {
            key      = "kubernetes.io/metadata.name"
            operator = "In"
            values   = ["ingress-nginx", "kube-system", "traefik"]
          }
        }
      }
      ports {
        port     = "8080"
        protocol = "TCP"
      }
    }
  }
}
