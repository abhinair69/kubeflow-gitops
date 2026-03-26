# KubeFlow GitOps - Resume Bullet Points

## For Resume (pick 3-4)

- Built a GitOps-driven Kubernetes platform deploying 3 microservices (Python, Node.js, Nginx) via ArgoCD with automated drift detection and self-healing, using Helm charts for templated multi-environment configuration

- Designed a separated CI/CD architecture where GitHub Actions handles build/push to GHCR with Git SHA-tagged immutable images, while ArgoCD independently watches Git and auto-deploys — eliminating manual deployments and ensuring Git as the single source of truth

- Implemented full-stack Kubernetes observability using kube-prometheus-stack (Prometheus scraping 18 targets, Grafana with 15+ pre-built dashboards, Alertmanager) for real-time cluster health, pod resource utilization, and network monitoring

- Engineered Helm charts with templated Deployments, Services, readiness/liveness probes, and CPU/memory resource limits, enabling one-command upgrades and instant rollbacks across environments

- Provisioned ephemeral development infrastructure using Terraform (EC2 + kind cluster) with a user-data bootstrap script, keeping total project cost under $2 by stopping instances when idle

- Configured Kubernetes health probes (readiness + liveness), resource requests/limits, and multi-replica deployments to achieve self-healing, zero-downtime deployments, and horizontal scaling

## For LinkedIn Summary

DevOps Engineer who built KubeFlow GitOps — a Kubernetes microservices platform deployed via ArgoCD with full GitOps workflow. Features separated CI/CD (GitHub Actions for build, ArgoCD for deploy), Helm-packaged services with templated configs, and Prometheus + Grafana monitoring across 18 targets. Push to Git → automatically deployed to the cluster. Infrastructure provisioned via Terraform on AWS.

## For Interview "Tell me about a project"

"I built KubeFlow GitOps, a microservices platform on Kubernetes using a full GitOps workflow. There are three services — a Python Flask API, a Node.js gateway, and an Nginx frontend — all packaged as Helm charts and deployed via ArgoCD. The key design decision was separating CI and CD: GitHub Actions builds Docker images and pushes them to GHCR tagged with the Git commit SHA, then updates the Helm values.yaml with the new tags. ArgoCD watches the repo and automatically deploys the changes. If someone manually modifies the cluster, ArgoCD detects the drift and reverts it — Git is always the source of truth. I also set up kube-prometheus-stack for monitoring, which gives Prometheus scraping 18 targets and Grafana with 15+ pre-built Kubernetes dashboards. The whole thing runs on a kind cluster inside an EC2 instance provisioned by Terraform, costing under $2 total."
