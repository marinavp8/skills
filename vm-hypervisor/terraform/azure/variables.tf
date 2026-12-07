variable "subscription_id" { type = string }
variable "region" {
  type    = string
  default = "westeurope"
}
variable "instance_type" {
  type    = string
  default = "Standard_F4s_v2" # 4 vCPU, 8 GiB
}
variable "disk_gb" {
  type    = number
  default = 30 # la imagen de Ubuntu no admite menos
}
variable "name" { type = string }
variable "ssh_cidr" {
  type        = string
  description = "Origen permitido para SSH, p. ej. tu IP/32"
}
variable "ssh_public_key_path" { type = string }
