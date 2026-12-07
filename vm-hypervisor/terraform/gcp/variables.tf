variable "project" { type = string }
variable "region" {
  type    = string
  default = "europe-west1"
}
variable "zone" {
  type    = string
  default = "europe-west1-b"
}
variable "instance_type" {
  type    = string
  default = "e2-custom-4-8192" # 4 vCPU, 8 GiB
}
variable "disk_gb" {
  type    = number
  default = 20
}
variable "name" { type = string }
variable "ssh_cidr" {
  type        = string
  description = "Origen permitido para SSH, p. ej. tu IP/32"
}
variable "ssh_public_key_path" { type = string }
