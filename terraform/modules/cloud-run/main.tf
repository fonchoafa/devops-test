# Runtime identity: least privilege instead of the default compute service account.
# https://cloud.google.com/run/docs/securing/service-identity
resource "google_service_account" "run" {
  account_id   = "${var.service_name}-sa"
  display_name = "Runtime identity for ${var.service_name}"
}

# Lets the service attach to Cloud SQL.
# https://cloud.google.com/sql/docs/mysql/connect-run
resource "google_project_iam_member" "cloudsql_client" {
  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = "serviceAccount:${google_service_account.run.email}"
}

# DB password lives in Secret Manager, injected as an env var at runtime.
# https://cloud.google.com/run/docs/configuring/services/secrets
resource "google_secret_manager_secret" "db_password" {
  secret_id = "${var.service_name}-db-password"
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "db_password" {
  secret      = google_secret_manager_secret.db_password.id
  secret_data = var.db_password
}

resource "google_secret_manager_secret_iam_member" "accessor" {
  secret_id = google_secret_manager_secret.db_password.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.run.email}"
}

# Multi-container (sidecar) service: nginx = ingress, php-fpm = sidecar.
# https://cloud.google.com/run/docs/deploying#sidecars
resource "google_cloud_run_v2_service" "app" {
  name                = var.service_name
  location            = var.region
  ingress             = var.ingress
  deletion_protection = false # fine for the test; true in prod

  template {
    service_account = google_service_account.run.email

    scaling {
      min_instance_count = 0
      max_instance_count = var.max_instances
    }

    # (2) Cloud SQL connection declared once on the service...
    volumes {
      name = "cloudsql"
      cloud_sql_instance {
        instances = [var.cloudsql_connection_name]
      }
    }

    # Ingress container: the only one with a port.
    containers {
      name  = "nginx"
      image = "${var.image_registry}/nginx-app:${var.image_tag}"

      ports {
        container_port = 8080
      }

      # (3) Don't start nginx until php's startup probe has passed.
      depends_on = ["php"]

      resources {
        limits = {
          cpu    = "1"
          memory = "256Mi"
        }
      }

      startup_probe {
        http_get {
          path = "/healthz" # goes through nginx -> php-fpm, hence the dependency above
          port = 8080
        }
        period_seconds    = 5
        failure_threshold = 6
      }
    }

    # Sidecar: no ports, reachable by nginx on 127.0.0.1:9000.
    containers {
      name  = "php"
      image = "${var.image_registry}/php-app:${var.image_tag}"

      # (1) DB settings belong on the PHP container only.
      env {
        name  = "DB_NAME"
        value = var.db_name
      }
      env {
        name  = "DB_USER"
        value = var.db_user
      }
      env {
        name  = "DB_SOCKET"
        value = "/cloudsql/${var.cloudsql_connection_name}"
      }
      env {
        name = "DB_PASSWORD"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.db_password.secret_id
            version = google_secret_manager_secret_version.db_password.version
          }
        }
      }

      # (2) ...and mounted into the container that talks to the database.
      volume_mounts {
        name       = "cloudsql"
        mount_path = "/cloudsql"
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
      }

      startup_probe {
        tcp_socket {
          port = 9000
        }
        period_seconds    = 3
        failure_threshold = 10
      }
    }
  }

  depends_on = [
    google_project_iam_member.cloudsql_client,
    google_secret_manager_secret_iam_member.accessor,
  ]
}

# Public invoker. The load balancer doesn't authenticate to Cloud Run, so it needs this too.
# If an org policy blocks allUsers, set allow_public_invoker = false and see the README note.
resource "google_cloud_run_v2_service_iam_member" "public" {
  count    = var.allow_public_invoker ? 1 : 0
  name     = google_cloud_run_v2_service.app.name
  location = var.region
  role     = "roles/run.invoker"
  member   = "allUsers"
}