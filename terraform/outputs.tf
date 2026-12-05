output "artifact_registry_url" {
  description = "Prefix for pushing images: <this>/<image>:<tag>"
  value       = "${google_artifact_registry_repository.app.location}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.app.repository_id}"
}

output "cloud_sql_connection_name" {
  value = module.cloud_sql.connection_name
}
output "service_url" {
  description = "Direct run.app URL of the Cloud Run service"
  value       = module.cloud_run.service_url
}

output "load_balancer_ip" {
  value = google_compute_global_address.lb.address
}

output "https_url" {
  value = var.lb_cert_mode == "none" ? null : "https://${google_compute_global_address.lb.address}.sslip.io"
}

output "static_bucket_name" {
  description = "Bucket that holds /static/* files (CI syncs app/static into it)"
  value       = google_storage_bucket.static_site.name
}