#!/bin/bash
# ──────────────────────────────────────────────────────────────
# Bootstrap script for K8s dev server
# Installs: Docker, kubectl, kind, Helm
# Runs automatically on first boot via EC2 user-data
# ──────────────────────────────────────────────────────────────
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

echo ">>> Updating system packages..."
apt-get update -y && apt-get upgrade -y

# ── Docker ────────────────────────────────────────────────────
echo ">>> Installing Docker..."
apt-get install -y ca-certificates curl gnupg
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
chmod a+r /etc/apt/keyrings/docker.gpg

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
  https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
  > /etc/apt/sources.list.d/docker.list

apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Let ubuntu user run docker without sudo
usermod -aG docker ubuntu

# ── kubectl ───────────────────────────────────────────────────
echo ">>> Installing kubectl..."
curl -fsSL https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl \
  -o /usr/local/bin/kubectl
chmod +x /usr/local/bin/kubectl

# ── kind ──────────────────────────────────────────────────────
echo ">>> Installing kind..."
curl -fsSL https://kind.sigs.k8s.io/dl/v0.24.0/kind-linux-amd64 -o /usr/local/bin/kind
chmod +x /usr/local/bin/kind

# ── Helm ──────────────────────────────────────────────────────
echo ">>> Installing Helm..."
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# ── Verification marker ──────────────────────────────────────
echo ">>> Writing completion marker..."
cat > /home/ubuntu/tools-installed.txt << 'MARKER'
All tools installed! Verify with:
  docker --version
  kubectl version --client
  kind --version
  helm version --short
MARKER
chown ubuntu:ubuntu /home/ubuntu/tools-installed.txt

echo ">>> Bootstrap complete!"
