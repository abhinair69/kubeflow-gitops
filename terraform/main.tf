# ──────────────────────────────────────────────────────────────
# KubeFlow GitOps — Dev Server
# Spins up a t3.medium with Docker, kubectl, kind, and Helm
# pre-installed. SSH in and start building.
#
# Usage:
#   terraform init && terraform apply
#   ssh -i ../k8s-dev-key.pem ubuntu@<public_ip>
#
# IMPORTANT: Stop the instance when you're not using it!
#   aws ec2 stop-instances --instance-ids <id> --region ap-south-1
#   (or just stop it from the AWS Console)
# ──────────────────────────────────────────────────────────────

terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.region
}

# ──────────────────────────────────────────────────────────────
# Variables
# ──────────────────────────────────────────────────────────────

variable "region" {
  default = "ap-south-1"
}

variable "instance_type" {
  default = "t3.medium"
}

# ──────────────────────────────────────────────────────────────
# SSH Key — auto-generated, saved locally
# ──────────────────────────────────────────────────────────────

resource "tls_private_key" "dev" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "dev" {
  key_name   = "k8s-dev-key"
  public_key = tls_private_key.dev.public_key_openssh
}

resource "local_file" "private_key" {
  content         = tls_private_key.dev.private_key_pem
  filename        = "${path.module}/../k8s-dev-key.pem"
  file_permission = "0400"
}

# ──────────────────────────────────────────────────────────────
# Latest Ubuntu 22.04 AMI
# ──────────────────────────────────────────────────────────────

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ──────────────────────────────────────────────────────────────
# Security Group — SSH + K8s dashboard ports
# ──────────────────────────────────────────────────────────────

resource "aws_security_group" "dev" {
  name        = "k8s-dev-sg"
  description = "SSH + K8s dev ports"

  # SSH
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # ArgoCD UI (we'll port-forward, but just in case)
  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Grafana
  ingress {
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ──────────────────────────────────────────────────────────────
# EC2 Instance
# ──────────────────────────────────────────────────────────────

resource "aws_instance" "dev" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.dev.key_name
  vpc_security_group_ids = [aws_security_group.dev.id]

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  user_data = file("${path.module}/user-data.sh")

  tags = {
    Name    = "k8s-dev-server"
    Project = "kubeflow-gitops"
  }
}

# ──────────────────────────────────────────────────────────────
# Outputs
# ──────────────────────────────────────────────────────────────

output "public_ip" {
  value = aws_instance.dev.public_ip
}

output "ssh_command" {
  value = "ssh -i k8s-dev-key.pem ubuntu@${aws_instance.dev.public_ip}"
}

output "instance_id" {
  value       = aws_instance.dev.id
  description = "Use this to stop/start: aws ec2 stop-instances --instance-ids <id> --region ap-south-1"
}
