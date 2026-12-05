variable "project_id" { type = string }
variable "region"     { type = string }

variable "service_name" {
  type    = string
  default = "php-nginx-app"
}

variable "image_registry" {
  description = "Artifact Registry path, e.g. europe-west1-docker.pkg.dev/<project>/app-images"
  type        = string
}

variable "image_tag" {
  description = "Tag for both images (git SHA from CI). Deliberately no default, never deploy 'latest'."
  type        = string
}

variable "cloudsql_connection_name" { type = string }
variable "db_name"                  { type = string }
variable "db_user"                  { type = string }

variable "db_password" {
  type      = string
  sensitive = true
}

variable "ingress" {
  description = "Use INGRESS_TRAFFIC_ALL until the load balancer exists, then INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER."
  type        = string
  default     = "INGRESS_TRAFFIC_ALL"
}

variable "allow_public_invoker" {
  description = "Grant allUsers run.invoker. Needed for public traffic, including via the load balancer."
  type        = bool
  default     = true
}

variable "max_instances" {
  type    = number
  default = 3
}