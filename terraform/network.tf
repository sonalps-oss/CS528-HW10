resource "google_compute_network" "hw10" {
  name                    = "hw10-network"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "hw10" {
  name          = "hw10-subnet"
  region        = var.region
  network       = google_compute_network.hw10.id
  ip_cidr_range = "10.20.0.0/24"
}

# Allow SSH through Identity-Aware Proxy.
resource "google_compute_firewall" "ssh" {
  name    = "hw10-allow-ssh"
  network = google_compute_network.hw10.name

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["hw10-ssh"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# Allow load-balancer health checks.
resource "google_compute_firewall" "health" {
  name    = "hw10-allow-health"
  network = google_compute_network.hw10.name

  source_ranges = [
    "130.211.0.0/22",
    "35.191.0.0/16"
  ]

  target_tags = ["hw10-web"]

  allow {
    protocol = "tcp"
    ports    = ["8080"]
  }
}

# Allow HTTP requests inside the HW10 network.
resource "google_compute_firewall" "http" {
  name    = "hw10-allow-http"
  network = google_compute_network.hw10.name

  source_ranges = ["10.20.0.0/24"]
  target_tags   = ["hw10-web"]

  allow {
    protocol = "tcp"
    ports    = ["8080"]
  }
}
