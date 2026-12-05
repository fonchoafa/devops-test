variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "europe-west1"
}

variable "static_site_bucket_name" {
  description = "Name of the GCS bucket for the static site"
  type        = string

}
variable "sql_instance_name" {
  description = "Base name of the Cloud SQL instance (a random suffix is appended)"
  type        = string
}

variable "database_name" {
  description = "Name of the application database"
  type        = string
}

variable "db_user" {
  description = "Application database user"
  type        = string
}

variable "db_password" {
  description = "Password for the application database user. Supply via TF_VAR_db_password, never in a file."
  type        = string
  sensitive   = true
}

variable "artifact_repo_name" {
  description = "Artifact Registry repository ID for container images"
  type        = string
  default     = "app-images"
}

variable "image_tag" {
  description = "Tag of the container images to deploy (git SHA from CI). No default on purpose, never deploy 'latest'."
  type        = string
}

variable "lb_cert_mode" {
  description = "HTTPS certificate: none (HTTP only), self_signed (instant, browser warning), managed (Google-managed on <ip>.sslip.io, 15-60 min)"
  type        = string
  default     = "self_signed"
}

variable "cloud_run_ingress" {
  description = "Cloud Run ingress. Use INGRESS_TRAFFIC_ALL while testing the service directly, INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER once the LB is verified."
  type        = string
  default     = "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"

  validation {
    condition     = contains(["INGRESS_TRAFFIC_ALL", "INGRESS_TRAFFIC_INTERNAL_ONLY", "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER"], var.cloud_run_ingress)
    error_message = "Must be INGRESS_TRAFFIC_ALL, INGRESS_TRAFFIC_INTERNAL_ONLY or INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER."
  }
}