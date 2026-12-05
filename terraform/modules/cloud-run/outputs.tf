output "service_name" { value = google_cloud_run_v2_service.app.name }
output "service_url" {
  description = "Direct run.app URL (only reachable while ingress allows it)"
  value       = google_cloud_run_v2_service.app.uri
}
output "service_account_email" { value = google_service_account.run.email }