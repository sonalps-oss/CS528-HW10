resource "google_compute_instance_group" "web" {
  for_each = local.web_servers

  name = "hw10-group-${each.key}"
  zone = each.value

  instances = [
    google_compute_instance.web[each.key].self_link
  ]

  named_port {
    name = "http"
    port = 8080
  }
}

resource "google_compute_region_health_check" "web" {
  name   = "hw10-health-check"
  region = var.region

  check_interval_sec  = 5
  timeout_sec         = 3
  healthy_threshold   = 2
  unhealthy_threshold = 2

  http_health_check {
    port         = 8080
    request_path = "/health"
  }
}

resource "google_compute_region_backend_service" "web" {
  name                  = "hw10-backend"
  region                = var.region
  protocol              = "TCP"
  load_balancing_scheme = "INTERNAL"
  network               = google_compute_network.hw10.id
  session_affinity      = "NONE"

  health_checks = [
    google_compute_region_health_check.web.id
  ]

  dynamic "backend" {
    for_each = google_compute_instance_group.web

    content {
      group          = backend.value.self_link
      balancing_mode = "CONNECTION"
    }
  }
}

resource "google_compute_address" "lb" {
  name         = "hw10-lb-ip"
  region       = var.region
  address_type = "INTERNAL"
  subnetwork   = google_compute_subnetwork.hw10.id
  address      = "10.20.0.100"
}

resource "google_compute_forwarding_rule" "lb" {
  name                  = "hw10-lb"
  region                = var.region
  load_balancing_scheme = "INTERNAL"
  ip_protocol           = "TCP"

  network         = google_compute_network.hw10.id
  subnetwork      = google_compute_subnetwork.hw10.id
  ip_address      = google_compute_address.lb.address
  backend_service = google_compute_region_backend_service.web.id

  ports = ["8080"]
}
