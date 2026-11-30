resource "kubernetes_service_account_v1" "job" {
  metadata {
    name      = var.name
    namespace = var.namespace
  }
  automount_service_account_token = false
}

resource "kubernetes_config_map_v1" "job" {
  metadata {
    name      = "${var.name}-config"
    namespace = var.namespace
  }
  data = {
    REPORT_NAME = var.name
  }
}

resource "kubernetes_cron_job_v1" "job" {
  metadata {
    name      = var.name
    namespace = var.namespace
  }

  spec {
    schedule                      = var.schedule
    timezone                      = var.time_zone
    concurrency_policy            = "Forbid"
    starting_deadline_seconds     = 300
    successful_jobs_history_limit = 3
    failed_jobs_history_limit     = 3

    job_template {
      metadata {}
      spec {
        backoff_limit              = 2
        active_deadline_seconds    = 3600
        ttl_seconds_after_finished = 86400

        template {
          metadata {}
          spec {
            service_account_name = kubernetes_service_account_v1.job.metadata[0].name
            restart_policy       = "OnFailure"

            security_context {
              run_as_non_root = true
              run_as_user     = 65532
              seccomp_profile {
                type = "RuntimeDefault"
              }
            }

            container {
              name    = "job"
              image   = var.image
              command = ["sh", "-c", "echo Running $REPORT_NAME at $(date -u)"]

              env_from {
                config_map_ref {
                  name = kubernetes_config_map_v1.job.metadata[0].name
                }
              }

              resources {
                requests = { cpu = "50m", memory = "64Mi" }
                limits   = { cpu = "250m", memory = "128Mi" }
              }

              security_context {
                allow_privilege_escalation = false
                read_only_root_filesystem  = true
                capabilities {
                  drop = ["ALL"]
                }
              }
            }
          }
        }
      }
    }
  }
}
