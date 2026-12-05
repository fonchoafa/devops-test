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