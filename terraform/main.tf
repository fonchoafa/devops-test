resource "google_storage_bucket" "static-site" {
  name          = var.static_site_bucket_name
  location      = var.region
  force_destroy = true # fine for the test; set to false in prod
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
}


