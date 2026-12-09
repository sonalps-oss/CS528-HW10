locals {
  common_metadata = {
    "hw10-project"      = var.project_id
    "hw10-bucket"       = var.existing_bucket
    "hw10-code-bucket"  = google_storage_bucket.code.name
    "hw10-instance"     = google_sql_database_instance.postgres.connection_name
    "hw10-secret"       = google_secret_manager_secret.database.secret_id
    "hw10-topic"        = google_pubsub_topic.forbidden.name
    "hw10-subscription" = google_pubsub_subscription.forbidden.name
  }
}

resource "google_compute_instance" "web" {
  for_each = local.web_servers

  name         = "hw10-web-${each.key}"
  zone         = each.value
  machine_type = var.web_machine_type

  tags = ["hw10-web", "hw10-ssh"]

  labels = {
    assignment = "hw10"
    role       = "web"
  }

  boot_disk {
    auto_delete = true

    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.hw10.id

    access_config {}
  }

  service_account {
    email  = google_service_account.web.email
    scopes = ["cloud-platform"]
  }

  metadata = merge(local.common_metadata, {
    "hw10-role" = "web"
  })

  metadata_startup_script = file("${path.module}/../scripts/startup.sh")

  depends_on = [
    google_storage_bucket_object.application,
    google_storage_bucket_iam_member.code_readers,
    google_storage_bucket_iam_member.existing_files,
    google_project_iam_member.web_roles,
    google_pubsub_topic_iam_member.publisher,
    google_secret_manager_secret_version.database,
    google_secret_manager_secret_iam_member.web,
    google_sql_database.application
  ]
}

resource "google_compute_instance" "reporter" {
  name         = "hw10-reporter"
  zone         = "${var.region}-a"
  machine_type = var.reporter_machine_type

  tags = ["hw10-ssh"]

  labels = {
    assignment = "hw10"
    role       = "reporter"
  }

  boot_disk {
    auto_delete = true

    initialize_params {
      image = "debian-cloud/debian-13"
      size  = 10
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.hw10.id

    access_config {}
  }

  service_account {
    email  = google_service_account.reporter.email
    scopes = ["cloud-platform"]
  }

  metadata = merge(local.common_metadata, {
    "hw10-role" = "reporter"
  })

  metadata_startup_script = file("${path.module}/../scripts/startup.sh")

  depends_on = [
    google_storage_bucket_object.application,
    google_storage_bucket_iam_member.code_readers,
    google_pubsub_subscription_iam_member.subscriber
  ]
}
