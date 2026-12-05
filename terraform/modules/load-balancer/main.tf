# Global external Application Load Balancer in front of Cloud Run.
# https://cloud.google.com/load-balancing/docs/https/setting-up-https-serverless

# Serverless NEG: tells the LB that the backend is a Cloud Run service.
resource "google_compute_region_network_endpoint_group" "run" {
  name                  = "${var.name_prefix}-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = var.cloud_run_service_name
  }
}

resource "google_compute_backend_service" "app" {
  name                  = "${var.name_prefix}-backend"
  protocol              = "HTTP"
  load_balancing_scheme = "EXTERNAL_MANAGED"

  backend {
    group = google_compute_region_network_endpoint_group.run.id
  }
}

# /static/* is served straight from Cloud Storage (with Cloud CDN).
# https://cloud.google.com/cdn/docs/setting-up-cdn-with-bucket
resource "google_compute_backend_bucket" "static" {
  name        = "${var.name_prefix}-static"
  bucket_name = var.static_bucket_name
  enable_cdn  = true
}

# The bucket must be readable by the LB; these are public static assets.
resource "google_storage_bucket_iam_member" "public_read" {
  bucket = var.static_bucket_name
  role   = "roles/storage.objectViewer"
  member = "allUsers"
}

resource "google_compute_url_map" "main" {
  name            = "${var.name_prefix}-urlmap"
  default_service = google_compute_backend_service.app.id

  host_rule {
    hosts        = ["*"]
    path_matcher = "main"
  }

  path_matcher {
    name            = "main"
    default_service = google_compute_backend_service.app.id

    path_rule {
      paths   = ["/static/*"]
      service = google_compute_backend_bucket.static.id
    }
  }
}