locals {
  web_servers = {
    a = "${var.region}-a"
    b = "${var.region}-b"
  }

  code_files = {
    "server.py"          = "../app/server.py"
    "db.py"              = "../app/db.py"
    "setup_schema.py"    = "../app/setup_schema.py"
    "show_rows.py"       = "../app/show_rows.py"
    "reporter.py"        = "../app/reporter.py"
    "requirements.txt"   = "../app/requirements.txt"
    "failover_client.py" = "../scripts/failover_client.py"
    "http-client"        = "../scripts/http-client"
  }
}

# ==========================================
# Service accounts
# ==========================================

resource "google_service_account" "web" {
  account_id   = "hw10-web-sa"
  display_name = "HW10 Web Server"
}

resource "google_service_account" "reporter" {
  account_id   = "hw10-reporter-sa"
  display_name = "HW10 Reporter"
}

resource "google_project_iam_member" "web_roles" {
  for_each = toset([
    "roles/cloudsql.client",
    "roles/logging.logWriter"
  ])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.web.email}"
}

# Read-only access to the existing HW2 bucket.
resource "google_storage_bucket_iam_member" "existing_files" {
  bucket = var.existing_bucket
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.web.email}"
}

# ==========================================
# HW10 deployment bucket
# ==========================================

resource "google_storage_bucket" "code" {
  name                        = "${var.project_id}-hw10-code"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

resource "google_storage_bucket_iam_member" "code_readers" {
  for_each = {
    web      = google_service_account.web.email
    reporter = google_service_account.reporter.email
  }

  bucket = google_storage_bucket.code.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${each.value}"
}

resource "google_storage_bucket_object" "application" {
  for_each = local.code_files

  name   = each.key
  bucket = google_storage_bucket.code.name
  source = "${path.module}/${each.value}"
}

# ==========================================
# Pub/Sub
# ==========================================

resource "google_pubsub_topic" "forbidden" {
  name = "hw10-forbidden"
}

resource "google_pubsub_subscription" "forbidden" {
  name                 = "hw10-forbidden-sub"
  topic                = google_pubsub_topic.forbidden.id
  ack_deadline_seconds = 20
}

resource "google_pubsub_topic_iam_member" "publisher" {
  topic  = google_pubsub_topic.forbidden.name
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:${google_service_account.web.email}"
}

resource "google_pubsub_subscription_iam_member" "subscriber" {
  subscription = google_pubsub_subscription.forbidden.name
  role         = "roles/pubsub.subscriber"
  member       = "serviceAccount:${google_service_account.reporter.email}"
}

# ==========================================
# Database credentials
# ==========================================

resource "random_password" "database" {
  length  = 32
  special = false
}

resource "google_secret_manager_secret" "database" {
  secret_id = "hw10-db-password"

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "database" {
  secret      = google_secret_manager_secret.database.id
  secret_data = random_password.database.result
}

resource "google_secret_manager_secret_iam_member" "web" {
  secret_id = google_secret_manager_secret.database.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.web.email}"
}

# ==========================================
# Cloud SQL PostgreSQL
# ==========================================

resource "google_sql_database_instance" "postgres" {
  name                = "hw10-postgres"
  database_version    = "POSTGRES_15"
  region              = var.region
  deletion_protection = false
  root_password       = random_password.database.result

  settings {
    tier              = var.sql_tier
    edition           = "ENTERPRISE"
    availability_type = "ZONAL"
    disk_size         = 10
    disk_type         = "PD_SSD"

    deletion_protection_enabled = false

    ip_configuration {
      ipv4_enabled = true
    }

    backup_configuration {
      enabled = false
    }
  }
}

resource "google_sql_database" "application" {
  name     = "hw10db"
  instance = google_sql_database_instance.postgres.name
}
