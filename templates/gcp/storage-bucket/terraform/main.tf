resource "google_storage_bucket" "main" {
  name                        = var.bucket_name
  location                    = upper(var.region)
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }

  soft_delete_policy {
    retention_duration_seconds = 604800
  }

  lifecycle_rule {
    condition {
      days_since_noncurrent_time = var.noncurrent_days
      with_state                 = "ARCHIVED"
    }
    action {
      type = "Delete"
    }
  }

  lifecycle_rule {
    condition {
      age = 1
    }
    action {
      type = "AbortIncompleteMultipartUpload"
    }
  }

  labels = { managed-by = "cloudforge", owner = var.prefix }
}

resource "google_storage_bucket_iam_member" "reader" {
  count  = var.reader_member == "" ? 0 : 1
  bucket = google_storage_bucket.main.name
  role   = "roles/storage.objectViewer"
  member = var.reader_member
}
