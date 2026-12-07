terraform {
  required_version = ">= 1.5"
  required_providers {
    google = { source = "hashicorp/google", version = "~> 6.0" }
  }
}

provider "google" {
  project = var.project
  region  = var.region
  zone    = var.zone
}

# Red propia para no heredar las reglas abiertas de la red "default".
resource "google_compute_network" "net" {
  name                    = "${var.name}-net"
  auto_create_subnetworks = true
}

resource "google_compute_firewall" "ssh" {
  name          = "${var.name}-ssh"
  network       = google_compute_network.net.id
  source_ranges = [var.ssh_cidr]
  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

resource "google_compute_firewall" "web" {
  name          = "${var.name}-web"
  network       = google_compute_network.net.id
  source_ranges = ["0.0.0.0/0"]
  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }
}

resource "google_compute_address" "ip" {
  name = "${var.name}-ip"
}

resource "google_compute_instance" "vm" {
  name         = var.name
  machine_type = var.instance_type

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = var.disk_gb
    }
  }

  network_interface {
    network = google_compute_network.net.id
    access_config { nat_ip = google_compute_address.ip.address }
  }

  scheduling {
    provisioning_model          = "SPOT"
    preemptible                 = true
    automatic_restart           = false
    instance_termination_action = "STOP"
  }

  metadata = {
    ssh-keys               = "deploy:${trimspace(file(pathexpand(var.ssh_public_key_path)))}"
    block-project-ssh-keys = "true"
  }
}

locals {
  public_ip = google_compute_address.ip.address
  ssh_user  = "deploy"
}
