terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

provider "aws" {
  region  = var.region
  profile = var.profile
  default_tags { tags = { Name = var.name, ManagedBy = "terraform" } }
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

# Usa la VPC por defecto de la región.
resource "aws_security_group" "web" {
  name_prefix = "${var.name}-"
}

resource "aws_vpc_security_group_ingress_rule" "in" {
  for_each          = { ssh = [22, var.ssh_cidr], http = [80, "0.0.0.0/0"], https = [443, "0.0.0.0/0"] }
  security_group_id = aws_security_group.web.id
  ip_protocol       = "tcp"
  from_port         = each.value[0]
  to_port           = each.value[0]
  cidr_ipv4         = each.value[1]
}

resource "aws_vpc_security_group_egress_rule" "out" {
  security_group_id = aws_security_group.web.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_key_pair" "this" {
  key_name_prefix = "${var.name}-"
  public_key      = file(pathexpand(var.ssh_public_key_path))
}

resource "aws_instance" "vm" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.this.key_name
  vpc_security_group_ids = [aws_security_group.web.id]

  instance_market_options {
    market_type = "spot"
    spot_options {
      spot_instance_type             = "persistent"
      instance_interruption_behavior = "stop"
    }
  }

  metadata_options { http_tokens = "required" }

  root_block_device {
    volume_size = var.disk_gb
    volume_type = "gp3"
    encrypted   = true
  }

  lifecycle { ignore_changes = [ami] }
}

resource "aws_eip" "ip" {
  instance = aws_instance.vm.id
  domain   = "vpc"
}

locals {
  public_ip = aws_eip.ip.public_ip
  ssh_user  = "ubuntu"
}
