# Cloud SQL (MySQL): one instance, one database, one application user.
# https://cloud.google.com/sql/docs/mysql/create-instance

# Random suffix: Cloud SQL names can't be reused for ~1 week after deletion.
resource "random_id" "db_name_suffix" {
  byte_length = 4
}

resource "google_sql_database_instance" "main" {
  name                = "${var.instance_name}-${random_id.db_name_suffix.hex}"
  database_version    = var.database_version
  region              = var.region
  deletion_protection = var.deletion_protection

  settings {
    tier    = var.tier
    edition = "ENTERPRISE" # db-f1-micro isn't available on Enterprise Plus
  }
}

# Application database
resource "google_sql_database" "database" {
  name     = var.database_name
  instance = google_sql_database_instance.main.name # includes the random suffix
}

# Application user (password supplied by the root module)
resource "google_sql_user" "users" {
  name     = var.user_name
  instance = google_sql_database_instance.main.name
  password = var.user_password
}