# KubeFlow GitOps — Kubernetes Microservices Platform

A GitOps-driven Kubernetes platform with three microservices deployed via ArgoCD, packaged with Helm, monitored by Prometheus + Grafana, and built through a CI pipeline on GitHub Actions.

## Architecture

```
    Push code to GitHub
         │
         ▼
  ┌─────────────────┐
  │  GitHub Actions  │
  │  CI Pipeline     │
  │                  │
  │  ✓ Lint          │
  │  ✓ Docker Build  │
  │  ✓ Push to GHCR  │
  │  ✓ Update Tags   │
  └────────┬────────┘
           │ commits new image tags to values.yaml
           ▼
  ┌─────────────────┐         ┌──────────────────────────────────────┐
  │  ArgoCD (GitOps) │────────▶│  Kubernetes Cluster                  │
  │  watches Git     │         │                                      │
  │  auto-syncs      │         │  ┌──────────┐   ┌───────────────┐   │
  └─────────────────┘         │  │ frontend  │──▶│   gateway     │   │
                              │  │ (nginx)   │   │  (node.js)    │   │
                              │  │  :80      │   │   :3000       │   │
                              │  └──────────┘   └───────┬───────┘   │
                              │                         │            │
                              │                  ┌──────▼───────┐   │
                              │                  │  quotes-api   │   │
                              │                  │  (python)     │   │
                              │                  │   :5000       │   │
                              │                  └──────────────┘   │
                              │                                      │
                              │  ┌──────────────────────────────┐   │
                              │  │  Prometheus → Grafana         │   │
                              │  │  18 targets │ 15+ dashboards  │   │
                              │  └──────────────────────────────┘   │
                              └──────────────────────────────────────┘
```

## DevOps Concepts Demonstrated

| Concept | How It's Used |
|---------|--------------|
| **Kubernetes** | Deployments, Services, NodePort, resource limits, health probes, self-healing |
| **Helm** | Templated manifests with values.yaml, upgrade/rollback, chart versioning |
| **GitOps (ArgoCD)** | Auto-sync from Git, drift detection (selfHeal), prune deleted resources |
| **CI/CD Separation** | GitHub Actions handles CI (build/push), ArgoCD handles CD (deploy) |
| **Microservices** | 3 services in 3 languages (Python, Node.js, Nginx) communicating via K8s DNS |
| **Container Registry** | Docker images pushed to GHCR, tagged with Git commit SHA |
| **Monitoring** | kube-prometheus-stack: Prometheus scraping 18 targets, Grafana with pre-built dashboards |
| **Infrastructure as Code** | Terraform provisions EC2 dev server with user-data bootstrap script |
| **Health Probes** | Readiness + liveness probes on all services for zero-downtime deploys |
| **Resource Management** | CPU/memory requests and limits on every container |

## Microservices

| Service | Language | Purpose | Replicas |
|---------|----------|---------|----------|
| **quotes-api** | Python / Flask | Returns DevOps/SRE quotes via REST API | 2 |
| **gateway** | Node.js / Express | Routes requests, aggregates health checks | 2 |
| **frontend** | Nginx + HTML/CSS/JS | Dashboard UI, proxies API calls to gateway | 1 |

### Request Flow

```
Browser → frontend (nginx :80) → gateway (node.js :3000) → quotes-api (flask :5000)
```

The frontend's nginx config proxies `/api/*` requests to the gateway service using Kubernetes DNS (`http://gateway:3000`). The gateway resolves the quotes-api service the same way (`http://quotes-api:5000`). This is K8s service discovery — no hardcoded IPs.

## GitOps Flow

```
Developer changes values.yaml (e.g., replicas: 2 → 3)
         │
         ▼
    Pushes to main
         │
         ▼
ArgoCD detects Git change (polls every 3 min)
         │
         ▼
ArgoCD renders Helm chart with new values
         │
         ▼
ArgoCD applies diff to cluster (adds 1 pod)
         │
         ▼
Cluster state matches Git — status: Synced ✓
```

**Self-healing**: If someone manually changes the cluster (e.g., scales to 5 replicas via kubectl), ArgoCD detects the drift and reverts it to match Git. Git is the single source of truth.

## CI Pipeline

```
  Push to services/**
         │
         ▼
  ┌──────────────────────────────────────────────────────────┐
  │  1. Detect Changes    Only build services that changed   │
  │  2. Lint              flake8 for Python                  │
  │  3. Build & Push      Docker build → GHCR (tagged with  │
  │                       git SHA for traceability)          │
  │  4. Update Manifests  sed updates values.yaml with new   │
  │                       image tags, commits back to Git    │
  └──────────────────────────────────────────────────────────┘
         │
         ▼
  ArgoCD picks up the new image tags → deploys automatically
```

- **Smart builds**: Only changed services are rebuilt (using `dorny/paths-filter`)
- **Immutable tags**: Images tagged with full Git SHA, not `latest`
- **CI ≠ CD**: Pipeline only builds and pushes. ArgoCD handles deployment. If CI fails, the running app is unaffected.

## Monitoring

kube-prometheus-stack provides full observability out of the box:

| Component | What It Does |
|-----------|-------------|
| **Prometheus** | Scrapes metrics from 18 targets: pods, nodes, K8s API server, kubelet, etcd |
| **Grafana** | 15+ pre-built dashboards for cluster health, pod resources, networking |
| **Alertmanager** | Routes alerts (configurable for Slack, PagerDuty, email) |
| **Node Exporter** | Exposes host-level metrics (CPU, memory, disk, network) |
| **kube-state-metrics** | Exposes K8s object state (deployment replicas, pod status, etc.) |

### Key Dashboards

- **Kubernetes / Compute Resources / Namespace (Pods)** — CPU and memory per pod
- **Kubernetes / Compute Resources / Cluster** — Overall cluster utilization
- **Kubernetes / Networking / Cluster** — Network traffic between services

## Project Structure

```
kubeflow-gitops/
├── .github/
│   └── workflows/
│       └── ci.yaml                # CI pipeline: build, push, update tags
├── argocd/
│   └── application.yaml           # ArgoCD app config (points to Helm chart)
├── helm/
│   └── kubeflow-gitops/
│       ├── Chart.yaml             # Chart metadata
│       ├── values.yaml            # Default config (replicas, images, resources)
│       └── templates/
│           ├── quotes-api.yaml    # Deployment + Service
│           ├── gateway.yaml       # Deployment + Service
│           └── frontend.yaml      # Deployment + NodePort Service
├── k8s/                           # Raw manifests (pre-Helm, kept for reference)
│   ├── quotes-api.yaml
│   ├── gateway.yaml
│   └── frontend.yaml
├── services/
│   ├── quotes-api/                # Python Flask API
│   │   ├── app.py
│   │   ├── requirements.txt
│   │   └── Dockerfile
│   ├── gateway/                   # Node.js Express gateway
│   │   ├── server.js
│   │   ├── package.json
│   │   └── Dockerfile
│   └── frontend/                  # Nginx static dashboard
│       ├── index.html
│       ├── nginx.conf
│       └── Dockerfile
└── terraform/                     # Dev server infrastructure
    ├── main.tf                    # EC2 + SG + SSH key
    └── user-data.sh               # Bootstrap: Docker, kubectl, kind, Helm
```

## Infrastructure

The development environment runs on a single EC2 instance:

| Resource | Spec | Purpose |
|----------|------|---------|
| **EC2** | t3.medium (2 vCPU, 4GB RAM) | Hosts the kind K8s cluster |
| **kind** | Kubernetes-in-Docker | Local K8s cluster (no EKS cost) |
| **Region** | ap-south-1 (Mumbai) | Lowest latency |
| **Storage** | 20GB gp3 | OS + Docker images + K8s |

### Cost

| Usage | Compute | Storage | Total |
|-------|---------|---------|-------|
| 10 hours (weekend project) | $0.47 | ~$0.40 | **~$0.87** |
| 20 hours (over 2 weeks) | $0.94 | ~$0.80 | **~$1.74** |
| After `terraform destroy` | $0 | $0 | **$0** |

## Tech Stack

- **Container Orchestration**: Kubernetes (kind)
- **Package Manager**: Helm 3
- **GitOps**: ArgoCD
- **CI**: GitHub Actions
- **Container Registry**: GitHub Container Registry (GHCR)
- **Monitoring**: Prometheus + Grafana (kube-prometheus-stack)
- **IaC**: Terraform
- **Languages**: Python (Flask), Node.js (Express), HTML/CSS/JS
- **Containerization**: Docker with health checks
