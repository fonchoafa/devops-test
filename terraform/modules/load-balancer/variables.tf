variable "name_prefix" { type = string }
variable "region" { type = string }
variable "cloud_run_service_name" { type = string }
variable "static_bucket_name" { type = string }
variable "ip_id" { type = string }
variable "ip_address" { type = string }

variable "cert_mode" {
  type    = string
  default = "none"
  validation {
    condition     = contains(["none", "self_signed", "managed"], var.cert_mode)
    error_message = "cert_mode must be none, self_signed or managed."
  }
}