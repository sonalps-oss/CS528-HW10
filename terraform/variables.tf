variable "project_id" {
  type    = string
  default = "directed-fabric-508221-d2"
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "existing_bucket" {
  type    = string
  default = "sonal-graph-2026-sps"
}

variable "web_machine_type" {
  type    = string
  default = "e2-small"
}

variable "reporter_machine_type" {
  type    = string
  default = "e2-small"
}

variable "sql_tier" {
  type    = string
  default = "db-g1-small"
}
