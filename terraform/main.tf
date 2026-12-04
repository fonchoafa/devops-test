resource "google_storage_bucket" "static-site" {
  name          = var.static_site_bucket_name
  location      = var.region
  force_destroy = true

  uniform_bucket_level_access = true
}
