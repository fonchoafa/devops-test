# Enable the APIs the stack needs; without these the first apply fails with 403s.
# https://cloud.google.com/service-usage/docs/enable-disable
locals {
  required_apis = [
    "sqladmin.googleapis.com",
    "run.googleapis.com",
    "compute.googleapis.com",
    "artifactregistry.googleapis.com",
    "secretmanager.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "cloudbuild.googleapis.com",
  ]
}

resource "google_project_service" "apis" {
  for_each           = toset(local.required_apis)
  service            = each.value
  disable_on_destroy = false # don't break other things in the project on destroy
}

# Bucket for static files
# https://cloud.google.com/storage/docs/creating-buckets
resource "google_storage_bucket" "static_site" {
  name                        = var.static_site_bucket_name
  location                    = var.region
  force_destroy               = true # fine for the test; set to false in prod
  uniform_bucket_level_access = true
}

# Cloud SQL (MySQL), see modules/cloud-sql
# https://cloud.google.com/sql/docs/mysql/create-instance
module "cloud_sql" {
  source = "./modules/cloud-sql"

  instance_name = var.sql_instance_name
  database_name = var.database_name
  user_name     = var.db_user
  user_password = var.db_password
  region        = var.region

  depends_on = [google_project_service.apis]
}

# https://cloud.google.com/artifact-registry/docs/docker
resource "google_artifact_registry_repository" "app" {
  repository_id = var.artifact_repo_name
  location      = var.region
  format        = "DOCKER"
  description   = "Container images for the PHP-FPM + Nginx application"

  depends_on = [google_project_service.apis]
}

# Resource renamed from "static-site" to "static_site" (naming convention).
# This keeps the existing bucket instead of destroying and recreating it.
moved {
  from = google_storage_bucket.static-site
  to   = google_storage_bucket.static_site
}

module "cloud_run" {
  source = "./modules/cloud-run"

  project_id               = var.project_id
  region                   = var.region
  image_registry           = google_artifact_registry_repository.app.registry_uri
  image_tag                = var.image_tag
  cloudsql_connection_name = module.cloud_sql.connection_name
  db_name                  = module.cloud_sql.database_name
  db_user                  = module.cloud_sql.user_name
  db_password              = var.db_password
  ingress                  = var.cloud_run_ingress

  depends_on = [google_project_service.apis]
}

# Global static IP: the "public IP" of the app (Cloud Run itself has none).
resource "google_compute_global_address" "lb" {
  name       = "php-nginx-app-ip"
  depends_on = [google_project_service.apis]
}

module "load_balancer" {
  source = "./modules/load-balancer"

  name_prefix            = "php-nginx-app"
  region                 = var.region
  cloud_run_service_name = module.cloud_run.service_name
  static_bucket_name     = google_storage_bucket.static_site.name
  ip_id                  = google_compute_global_address.lb.id
  ip_address             = google_compute_global_address.lb.address
  cert_mode              = var.lb_cert_mode

  depends_on = [google_project_service.apis]
}
