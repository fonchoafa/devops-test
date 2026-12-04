variable "instance_name" {
  description = "The name of the Cloud SQL instance."
  type        = string
}

variable "region" {
  description = "The region where the Cloud SQL instance will be created."
  type        = string
  default     = "europe-west1"
}

variable "database_version" {
  description = "The version of the database."
  type        = string
  default     = "MYSQL_8_0"
}

variable "tier" {
  description = "The tier of the Cloud SQL instance."
  type        = string
  default     = "db-f1-micro"
}

variable "deletion_protection" {
  description = "Whether to enable deletion protection for the Cloud SQL instance."
  type        = bool
  default     = false
}

variable "database_name" {
  description = "The name of the database to create."
  type        = string
}

variable "user_name" {
  description = "The name of the user to create."
  type        = string
}

variable "user_password" {
  description = "The password for the user."
  type        = string
  sensitive   = true
}

