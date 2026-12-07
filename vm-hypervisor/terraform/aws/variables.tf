variable "region" {
  type    = string
  default = "eu-west-1"
}
variable "profile" {
  type    = string
  default = null
}
variable "instance_type" {
  type    = string
  default = "c6a.xlarge" # 4 vCPU, 8 GiB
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
