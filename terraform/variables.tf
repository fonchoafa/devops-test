variable "project_id" {
  type        = string
  description = "GCP project ID"
}

variable "region" {
  type        = string
  description = "GCP region"
  default     = "europe-west1"
}

variable "static_site_bucket_name" {
  type        = string
  description = "Name of the GCS bucket for the static site"
  default     = "static_site_bucket"
}