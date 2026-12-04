output "connection_name" {
  description = "Connection name (project:region:instance). Used by Cloud Run's Cloud SQL attachment."
  value       = google_sql_database_instance.main.connection_name
}

output "instance_name" {
  description = "Full instance name including the random suffix."
  value       = google_sql_database_instance.main.name
}

output "database_name" {
  description = "Name of the created database."
  value       = google_sql_database.database.name
}

output "user_name" {
  description = "Name of the created database user."
  value       = google_sql_user.users.name
}

output "public_ip_address" {
  description = "Public IPv4 address of the instance (only useful for debugging; Cloud Run uses connection_name)."
  value       = google_sql_database_instance.main.public_ip_address
}