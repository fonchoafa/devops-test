locals {
  https_enabled = var.cert_mode != "none"
  # Free wildcard DNS: <ip>.sslip.io resolves to <ip>, so no domain purchase is needed.
  domain = "${var.ip_address}.sslip.io"
}

# --- Certificates -----------------------------------------------------------
# Option 1: Google-managed (needs the domain to resolve to the LB IP; 15-60 min)
# https://cloud.google.com/load-balancing/docs/ssl-certificates/google-managed-certs
resource "google_compute_managed_ssl_certificate" "managed" {
  count = var.cert_mode == "managed" ? 1 : 0
  name  = "${var.name_prefix}-managed-cert"
  managed {
    domains = [local.domain]
  }
}

# Option 2: self-signed (works immediately; browsers warn, so test with curl -k)
resource "tls_private_key" "self" {
  count     = var.cert_mode == "self_signed" ? 1 : 0
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "self" {
  count           = var.cert_mode == "self_signed" ? 1 : 0
  private_key_pem = tls_private_key.self[0].private_key_pem
  subject {
    common_name = local.domain
  }
  dns_names             = [local.domain]
  ip_addresses          = [var.ip_address]
  validity_period_hours = 8760
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]
}

resource "google_compute_ssl_certificate" "self" {
  count       = var.cert_mode == "self_signed" ? 1 : 0
  name_prefix = "${var.name_prefix}-selfsigned-"
  private_key = tls_private_key.self[0].private_key_pem
  certificate = tls_self_signed_cert.self[0].cert_pem

  lifecycle {
    create_before_destroy = true # required so the cert can be swapped on the proxy
  }
}

# --- HTTPS ------------------------------------------------------------------
resource "google_compute_target_https_proxy" "https" {
  count            = local.https_enabled ? 1 : 0
  name             = "${var.name_prefix}-https-proxy"
  url_map          = google_compute_url_map.main.id
  ssl_certificates = [var.cert_mode == "managed" ? google_compute_managed_ssl_certificate.managed[0].id : google_compute_ssl_certificate.self[0].id]
}

resource "google_compute_global_forwarding_rule" "https" {
  count                 = local.https_enabled ? 1 : 0
  name                  = "${var.name_prefix}-https"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  target                = google_compute_target_https_proxy.https[0].id
  ip_address            = var.ip_id
  port_range            = "443"
}

# --- HTTP: redirects to HTTPS when enabled, otherwise serves the app ---------
resource "google_compute_url_map" "redirect" {
  count = local.https_enabled ? 1 : 0
  name  = "${var.name_prefix}-http-redirect"
  default_url_redirect {
    https_redirect = true
    strip_query    = false
  }
}

resource "google_compute_target_http_proxy" "http" {
  name    = "${var.name_prefix}-http-proxy"
  url_map = local.https_enabled ? google_compute_url_map.redirect[0].id : google_compute_url_map.main.id
}

resource "google_compute_global_forwarding_rule" "http" {
  name                  = "${var.name_prefix}-http"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  target                = google_compute_target_http_proxy.http.id
  ip_address            = var.ip_id
  port_range            = "80"
}