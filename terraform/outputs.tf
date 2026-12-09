output "load_balancer_ip" {
  value = google_compute_address.lb.address
}

output "load_balancer_url" {
  value = "http://${google_compute_address.lb.address}:8080"
}

output "web_servers" {
  value = {
    for key, vm in google_compute_instance.web :
    key => {
      name = vm.name
      zone = vm.zone
      ip   = vm.network_interface[0].network_ip
    }
  }
}

output "reporter_vm" {
  value = google_compute_instance.reporter.name
}

output "sql_instance" {
  value = google_sql_database_instance.postgres.connection_name
}

output "deployment_bucket" {
  value = google_storage_bucket.code.name
}

output "pubsub_topic" {
  value = google_pubsub_topic.forbidden.name
}

output "pubsub_subscription" {
  value = google_pubsub_subscription.forbidden.name
}
