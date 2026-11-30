locals {
  labels = { "app.kubernetes.io/name" = "postgres", "app.kubernetes.io/part-of" = "cloudforge" }
}

resource "kubernetes_namespace_v1" "db" {
  metadata {
    name = var.namespace
    labels = {
      "pod-security.kubernetes.io/enforce" = "restricted"
      "pod-security.kubernetes.io/warn"    = "restricted"
    }
  }
}

resource "kubernetes_resource_quota_v1" "db" {
  metadata {
    name      = "database-quota"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"           = "4"
      "requests.memory"        = "8Gi"
      "persistentvolumeclaims" = "4"
      "requests.storage"       = "200Gi"
    }
  }
}

resource "kubernetes_limit_range_v1" "db" {
  metadata {
    name      = "defaults"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
  }
  spec {
    limit {
      type            = "Container"
      default         = { cpu = "1", memory = "1Gi" }
      default_request = { cpu = "250m", memory = "512Mi" }
    }
  }
}

resource "kubernetes_service_account_v1" "db" {
  metadata {
    name      = "postgres"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
  }
  automount_service_account_token = false
}

resource "kubernetes_config_map_v1" "db" {
  metadata {
    name      = "postgres-config"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
  }
  data = {
    PGDATA      = "/var/lib/postgresql/data/pgdata"
    POSTGRES_DB = "app"
  }
}

# Stable DNS for each pod (postgres-0.postgres-headless...), used by the StatefulSet.
resource "kubernetes_service_v1" "headless" {
  metadata {
    name      = "postgres-headless"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
    labels    = local.labels
  }
  spec {
    cluster_ip = "None"
    selector   = local.labels
    port {
      name = "postgres"
      port = 5432
    }
  }
}

resource "kubernetes_service_v1" "db" {
  metadata {
    name      = "postgres"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
    labels    = local.labels
  }
  spec {
    selector = local.labels
    port {
      name        = "postgres"
      port        = 5432
      target_port = 5432
    }
  }
}

resource "kubernetes_stateful_set_v1" "db" {
  metadata {
    name      = "postgres"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
    labels    = local.labels
  }

  spec {
    service_name = kubernetes_service_v1.headless.metadata[0].name
    replicas     = 1

    selector {
      match_labels = local.labels
    }

    template {
      metadata {
        labels = local.labels
      }

      spec {
        service_account_name             = kubernetes_service_account_v1.db.metadata[0].name
        priority_class_name              = kubernetes_priority_class_v1.db.metadata[0].name
        termination_grace_period_seconds = 60

        security_context {
          run_as_non_root = true
          run_as_user     = 999
          fs_group        = 999
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        container {
          name  = "postgres"
          image = var.image

          port {
            name           = "postgres"
            container_port = 5432
          }

          env_from {
            config_map_ref {
              name = kubernetes_config_map_v1.db.metadata[0].name
            }
          }

          env_from {
            secret_ref {
              name = var.credentials_secret
            }
          }

          resources {
            requests = { cpu = "500m", memory = "1Gi" }
            limits   = { cpu = "2", memory = "2Gi" }
          }

          readiness_probe {
            exec {
              command = ["sh", "-c", "pg_isready -U \"$POSTGRES_USER\" -d app"]
            }
            period_seconds = 10
          }

          liveness_probe {
            exec {
              command = ["sh", "-c", "pg_isready -U \"$POSTGRES_USER\" -d app"]
            }
            initial_delay_seconds = 30
            period_seconds        = 20
          }

          volume_mount {
            name       = "data"
            mount_path = "/var/lib/postgresql/data"
          }

          volume_mount {
            name       = "run"
            mount_path = "/var/run/postgresql"
          }

          security_context {
            allow_privilege_escalation = false
            capabilities {
              drop = ["ALL"]
            }
          }
        }

        volume {
          name = "run"
          empty_dir {}
        }
      }
    }

    volume_claim_template {
      metadata {
        name = "data"
      }
      spec {
        access_modes       = ["ReadWriteOnce"]
        storage_class_name = var.storage_class == "" ? null : var.storage_class
        resources {
          requests = { storage = var.storage_size }
        }
      }
    }

    persistent_volume_claim_retention_policy {
      when_deleted = "Retain"
      when_scaled  = "Retain"
    }
  }
}

# A single-replica database should not be preempted to make room for ordinary pods.
resource "kubernetes_priority_class_v1" "db" {
  metadata {
    name = "${var.namespace}-database"
  }
  value          = 100000
  global_default = false
  description    = "Databases in ${var.namespace}: scheduled ahead of ordinary workloads."
}

resource "kubernetes_network_policy_v1" "default_deny" {
  metadata {
    name      = "default-deny"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]
  }
}

resource "kubernetes_network_policy_v1" "clients" {
  metadata {
    name      = "allow-clients"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = local.labels
    }
    policy_types = ["Ingress"]

    ingress {
      dynamic "from" {
        for_each = var.client_namespaces
        content {
          namespace_selector {
            match_labels = { "kubernetes.io/metadata.name" = from.value }
          }
        }
      }
      ports {
        port     = "5432"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_network_policy_v1" "dns" {
  metadata {
    name      = "allow-dns"
    namespace = kubernetes_namespace_v1.db.metadata[0].name
  }
  spec {
    pod_selector {}
    policy_types = ["Egress"]

    egress {
      to {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "kube-system" }
        }
      }
      ports {
        port     = "53"
        protocol = "UDP"
      }
      ports {
        port     = "53"
        protocol = "TCP"
      }
    }
  }
}
