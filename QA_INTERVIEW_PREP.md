# KubeFlow GitOps - Interview Q&A Preparation

## Kubernetes Fundamentals

### Q1: Walk me through the architecture of your project.
**A:** KubeFlow GitOps is a microservices platform with three services running on Kubernetes:

1. **Frontend** (Nginx) — serves a static dashboard and proxies `/api/*` requests to the gateway using Kubernetes service DNS
2. **Gateway** (Node.js/Express) — routes API requests, aggregates health checks from all services
3. **Quotes-API** (Python/Flask) — the backend service that returns DevOps quotes

These are packaged as Helm charts and deployed via ArgoCD (GitOps). The CI pipeline (GitHub Actions) builds Docker images, pushes them to GHCR, and updates the image tags in `values.yaml`. ArgoCD watches the Git repo and auto-deploys any changes. Prometheus + Grafana provide monitoring across the entire cluster.

Infrastructure is a Terraform-provisioned EC2 instance running a kind (Kubernetes-in-Docker) cluster.

---

### Q2: What is a Pod, and why not just use Docker containers directly?
**A:** A Pod is the smallest deployable unit in K8s — it wraps one or more containers that share networking and storage. You don't run containers directly because:

1. **Orchestration**: K8s manages pod lifecycle — scheduling, restarting crashed containers, distributing across nodes
2. **Service discovery**: Pods get DNS names automatically via Services
3. **Declarative state**: You say "I want 3 replicas" and K8s maintains that count. With raw Docker, you'd have to monitor and restart manually
4. **Health management**: K8s uses readiness/liveness probes to check if pods are healthy and routes traffic accordingly

In this project, if I delete a quotes-api pod, K8s immediately creates a replacement because the Deployment says `replicas: 2`.

---

### Q3: What's the difference between a Deployment and a Pod?
**A:** A Pod is a single instance of your container. A Deployment is a controller that manages pods:

- **Pod**: "Run this one container right now." If it dies, it's gone.
- **Deployment**: "Always maintain 2 copies of this container." If one dies, create a replacement. If I update the image, do a rolling update.

You almost never create Pods directly in production. You create Deployments, which create ReplicaSets, which create Pods. The Deployment handles rolling updates and rollbacks.

---

### Q4: How do Services work in Kubernetes? How do your microservices find each other?
**A:** A Service gives a stable DNS name and IP to a set of pods. In my project:

- `quotes-api` pods have random names like `quotes-api-fc7f66847-5rvxb`
- The Service `quotes-api` provides a stable DNS name: `http://quotes-api:5000`
- The gateway connects to `http://quotes-api:5000` — K8s DNS resolves this to a healthy pod

When a pod dies and a new one is created with a different IP, the Service automatically routes to the new pod. The gateway doesn't need to know or care.

I used three Service types:
- **ClusterIP** (default) for quotes-api and gateway — only accessible inside the cluster
- **NodePort** for frontend — exposes port 30080 on the node so browsers can access it

---

### Q5: Explain readiness and liveness probes. Why do you have both?
**A:** They serve different purposes:

- **Liveness probe**: "Is this container alive?" If it fails, K8s kills and restarts the pod. Catches containers that are running but deadlocked or frozen.
- **Readiness probe**: "Can this container accept traffic?" If it fails, K8s removes the pod from the Service (stops sending traffic) but doesn't kill it. Useful during startup or temporary issues.

In my project, both probes hit the `/health` endpoint:
```yaml
readinessProbe:
  httpGet:
    path: /health
    port: 5000
  initialDelaySeconds: 5    # Wait 5s before first check
  periodSeconds: 10         # Check every 10s
```

Why both? Imagine the quotes-api is starting up and connecting to a database. The liveness probe prevents K8s from killing it during startup (thanks to `initialDelaySeconds`). The readiness probe prevents traffic from being sent before the app is ready. Without readiness probes, users would see 502 errors during deployments.

---

### Q6: What are resource requests and limits? Why are they important?
**A:** They control how much CPU and memory a container can use:

- **Requests**: The minimum guaranteed resources. K8s uses this for scheduling — "don't put this pod on a node with less than 64Mi free memory."
- **Limits**: The maximum allowed. If a container exceeds its memory limit, K8s kills it (OOMKilled). If it exceeds CPU, it gets throttled.

```yaml
resources:
  requests:
    cpu: 50m        # 0.05 CPU cores guaranteed
    memory: 64Mi    # 64MB RAM guaranteed
  limits:
    cpu: 200m       # Max 0.2 CPU cores
    memory: 128Mi   # Max 128MB — killed if exceeded
```

Without these:
- A single pod could consume all node resources and starve other pods
- K8s scheduler can't make intelligent placement decisions
- You can't do capacity planning

In production, you'd tune these based on actual usage metrics from Prometheus.

---

## Helm

### Q7: Why use Helm instead of raw Kubernetes YAML?
**A:** Raw YAML works for small projects, but doesn't scale. Problems I hit:

1. **Repetition**: Each service had nearly identical YAML — same resource limits, probe config, etc. With Helm, I template those and set values once in `values.yaml`.
2. **Environment differences**: Dev needs 1 replica, prod needs 5. With raw YAML, you'd maintain separate files. With Helm: `helm install --set quotesApi.replicas=5`.
3. **No rollback**: With `kubectl apply`, there's no easy way to undo. Helm tracks releases: `helm rollback kubeflow 1` instantly reverts.
4. **No history**: `helm history kubeflow` shows every deployment with timestamps and status.

The Helm chart is the same YAML but with `{{ .Values.xxx }}` placeholders. For example:
```yaml
replicas: {{ .Values.quotesApi.replicas }}
image: "{{ .Values.quotesApi.image.repository }}:{{ .Values.quotesApi.image.tag }}"
```

---

### Q8: What's in a Helm chart? Explain the structure.
**A:** A Helm chart has three key parts:

1. **Chart.yaml** — metadata: chart name, version, description
2. **values.yaml** — default configuration values (replicas, image tags, resource limits)
3. **templates/** — Kubernetes YAML files with Go template syntax (`{{ .Values.xxx }}`)

When you run `helm install`, Helm renders the templates by substituting values and applies the resulting YAML to the cluster. It's like Terraform's `terraform.tfvars` + `.tf` files.

You override values per environment:
```bash
helm install myapp . -f values-prod.yaml           # file override
helm install myapp . --set quotesApi.replicas=5     # CLI override
```

---

### Q9: How does Helm handle upgrades and rollbacks?
**A:** Every `helm install` or `helm upgrade` creates a numbered **release revision**:

```
REVISION    STATUS      DESCRIPTION
1           deployed    Initial install
2           deployed    Scaled to 3 replicas
3           deployed    Updated image tag
```

`helm upgrade` computes the diff between the current release and the new values, then applies only the changes (like `terraform apply`).

`helm rollback kubeflow 1` reverts to revision 1 — K8s rolls pods back to the previous image. This is much safer than manually editing YAML and re-applying.

Under the hood, Helm stores release history as Secrets in the K8s cluster (you can see them with `kubectl get secrets -l owner=helm`).

---

## GitOps & ArgoCD

### Q10: What is GitOps and why did you use it?
**A:** GitOps is a deployment model where Git is the single source of truth for your infrastructure and application state. The key principles:

1. **Declarative**: The desired state is defined in Git (Helm charts, values.yaml)
2. **Versioned**: Every change is a Git commit with history, author, and diff
3. **Automated**: A controller (ArgoCD) continuously reconciles the cluster to match Git
4. **Observable**: You can always see the current state vs. desired state

Why I used it over traditional CI/CD deployment:
- **Separation of concerns**: CI builds and tests. CD is handled by ArgoCD. If CI breaks, the running app is unaffected.
- **Drift detection**: If someone manually scales to 10 replicas, ArgoCD reverts it to match Git.
- **Audit trail**: Every deployment is a Git commit. "Who deployed what and when?" is answered by `git log`.
- **Rollback**: Revert a deployment by reverting a Git commit.

---

### Q11: How does ArgoCD work in your project?
**A:** ArgoCD is a K8s operator that watches a Git repo and syncs the cluster to match:

1. I created an `Application` resource pointing to my Helm chart in Git:
   ```yaml
   source:
     repoURL: https://github.com/abhinair69/kubeflow-gitops.git
     path: helm/kubeflow-gitops
   ```

2. ArgoCD polls the repo every 3 minutes (configurable)

3. When it detects a change (e.g., new image tag in `values.yaml`), it renders the Helm chart and compares the output with the current cluster state

4. It applies the diff — creating, updating, or deleting resources as needed

Key sync policies I configured:
- `automated` — sync without manual approval
- `prune: true` — delete resources that are removed from Git
- `selfHeal: true` — revert manual cluster changes (drift detection)

---

### Q12: What happens if someone runs `kubectl scale deployment quotes-api --replicas=10`?
**A:** ArgoCD detects this as drift because the cluster state (10 replicas) doesn't match Git (2 replicas). With `selfHeal: true`, ArgoCD automatically scales it back to 2.

This is the core value of GitOps — the cluster always matches what's in Git. You can't have "snowflake" configurations that drift over time.

If you legitimately want 10 replicas, you change `values.yaml` in Git and push. ArgoCD deploys it, and now Git and the cluster agree.

---

### Q13: Why separate CI and CD? What's wrong with GitHub Actions doing both?
**A:** In my DeployPilot project, GitHub Actions did everything: test, build, SSH into EC2, and deploy. Problems with this approach:

1. **Single point of failure**: If GitHub Actions is down, you can't deploy. With ArgoCD running inside the cluster, deployments work even if GitHub is offline.
2. **Security**: GitHub Actions needs SSH keys or K8s credentials to deploy. ArgoCD runs inside the cluster — it already has access.
3. **Drift**: With push-based deployment, there's no ongoing monitoring. If someone changes the cluster, nobody knows. ArgoCD continuously watches for drift.
4. **Rollback**: With CI-based deploy, rolling back means re-running a pipeline. With GitOps, it's just `git revert`.

The separation also means CI can fail (bad lint, failed test) without affecting the running application. The last known good state stays deployed.

---

## CI Pipeline

### Q14: Explain your CI pipeline step by step.
**A:** The pipeline (`.github/workflows/ci.yaml`) has 5 jobs:

1. **changes** — uses `dorny/paths-filter` to detect which services were modified. If only `services/gateway/` changed, only the gateway is rebuilt. Saves time and compute.

2. **build-quotes-api** — (only if quotes-api changed): lints Python with flake8, builds Docker image, pushes to GHCR tagged with the full Git commit SHA.

3. **build-gateway** — same for Node.js gateway.

4. **build-frontend** — same for Nginx frontend.

5. **update-manifests** — runs after all builds. Uses `sed` to update `values.yaml` with new image tags and `pullPolicy: Always`. Commits and pushes to Git. ArgoCD picks up this commit and deploys.

Jobs 2-4 run in parallel. Job 5 waits for all to complete.

---

### Q15: Why tag images with Git SHA instead of `latest`?
**A:** `latest` is dangerous because:

1. **Not immutable**: If you push a new `latest`, all existing references now point to different code. You can't tell which version is running.
2. **No traceability**: "What code is in production?" With `latest`, you don't know. With `c4a6c1d...`, you can `git show c4a6c1d` and see exactly what's deployed.
3. **Caching issues**: K8s might cache the `latest` image and not pull the new one. With unique SHA tags, each version is a distinct image.
4. **Rollback**: To rollback with `latest`, you need to rebuild the old code. With SHA tags, the old image still exists in the registry — just point to the previous SHA.

My pipeline tags with both SHA (for production) and `latest` (for convenience during local dev).

---

### Q16: How does the "update manifests" step work? Isn't it a circular trigger?
**A:** The update-manifests job uses `sed` to replace the image tags in `values.yaml`:
```bash
sed -i 's|tag:.*|tag: c4a6c1d...|' values.yaml
```

Then commits and pushes. This doesn't cause a circular trigger because the CI pipeline only runs on changes to `services/**` (via the `paths` filter). The manifests commit only changes `helm/` files, which doesn't match the path filter.

ArgoCD picks up the new commit, renders the Helm chart with the new image tags, and deploys.

---

## Monitoring

### Q17: What is kube-prometheus-stack and why did you choose it?
**A:** kube-prometheus-stack is a Helm chart that installs a complete monitoring stack in one command:

- **Prometheus** — metrics collection, scrapes endpoints every 30s
- **Grafana** — visualization with 15+ pre-built Kubernetes dashboards
- **Alertmanager** — routes alerts to Slack, email, PagerDuty
- **Node Exporter** — host-level metrics (CPU, memory, disk)
- **kube-state-metrics** — K8s object state (deployment replicas, pod phases)

I chose it because:
1. **Production-standard**: It's what most companies use for K8s monitoring
2. **Pre-configured**: 18 scrape targets and 15+ dashboards out of the box
3. **One command**: `helm install monitoring prometheus-community/kube-prometheus-stack`
4. **Interview-ready**: Interviewers expect to see Prometheus + Grafana on K8s projects

In my DeployPilot project, I set up Prometheus and Grafana manually with Docker. Here, the Helm chart handles everything — that's the power of the K8s ecosystem.

---

### Q18: What metrics does Prometheus scrape in your cluster?
**A:** 18 active targets across several categories:

1. **K8s control plane**: API server, etcd, scheduler, controller manager — cluster health
2. **Kubelet**: Pod lifecycle metrics, container resource usage
3. **kube-state-metrics**: Deployment replica counts, pod status, node conditions
4. **Node Exporter**: Host CPU, memory, disk I/O, network throughput
5. **CoreDNS**: DNS query rates and errors
6. **Prometheus itself**: Self-monitoring metrics

For my application services, Prometheus monitors pod-level CPU and memory usage via kubelet cAdvisor metrics. To expose custom application metrics (like request latency or error rates), I'd add a `/metrics` endpoint in the Flask and Express apps and create a ServiceMonitor custom resource.

---

### Q19: How would you set up alerting for your services?
**A:** Alertmanager is already installed. I'd configure it in three steps:

1. **Define alert rules** as PrometheusRule resources:
   ```yaml
   - alert: HighPodCPU
     expr: rate(container_cpu_usage_seconds_total{pod=~"quotes-api.*"}[5m]) > 0.8
     for: 5m
     labels:
       severity: warning
     annotations:
       summary: "quotes-api CPU above 80% for 5 minutes"
   ```

2. **Configure receivers** in Alertmanager (Slack webhook, email, PagerDuty)

3. **Set routing rules** to send critical alerts to PagerDuty and warnings to Slack

This is similar to how IncidentIQ uses CloudWatch alarms + SNS, but Prometheus alerting is more flexible with its query language (PromQL).

---

## Infrastructure & Terraform

### Q20: Why kind instead of EKS or Minikube?
**A:** Three options considered:

- **EKS**: Production-grade, but costs ~$72/month just for the control plane. Overkill for a portfolio project.
- **Minikube**: Uses a VM, heavier than kind. Harder to configure port mappings.
- **kind**: Runs K8s inside Docker containers. Lightweight, fast to create/destroy, and the cluster behaves like real K8s.

Kind is the best choice for learning and development because:
1. It's free — runs on any machine with Docker
2. Cluster creation takes ~30 seconds
3. It supports multi-node clusters (multiple Docker containers acting as K8s nodes)
4. It's used by the Kubernetes project itself for testing

The tradeoff: kind doesn't have cloud integrations (LoadBalancer, EBS volumes, IAM roles). For production, you'd use EKS.

---

### Q21: How does your Terraform bootstrap script work?
**A:** The `user-data.sh` script runs automatically on first EC2 boot. It installs:

1. **Docker** — container runtime (from Docker's official apt repo)
2. **kubectl** — K8s CLI (from Kubernetes release page)
3. **kind** — K8s-in-Docker (single binary download)
4. **Helm** — K8s package manager (official install script)

It also adds the `ubuntu` user to the Docker group (no sudo needed) and writes a marker file so I can verify installation completed.

The Terraform also auto-generates an SSH key pair — no manual key management. The private key is saved locally, the public key is uploaded to AWS.

---

## Security

### Q22: Your security group allows 0.0.0.0/0. How would you secure this for production?
**A:** For a dev environment, open access is acceptable. For production:

1. **Restrict SSH**: Limit port 22 to my IP or a VPN CIDR, not `0.0.0.0/0`
2. **Remove NodePort access**: Use an Ingress controller with TLS termination instead of exposing NodePorts directly
3. **ArgoCD**: Access via VPN or kubectl port-forward only — never exposed to the internet
4. **Grafana**: Put behind an authentication proxy or restrict to internal network
5. **Network Policies**: Add K8s NetworkPolicies to restrict pod-to-pod communication (e.g., only gateway can talk to quotes-api)

---

### Q23: How would you handle secrets in Kubernetes?
**A:** In this project, I used environment variables for service URLs (not sensitive). For real secrets:

1. **K8s Secrets**: Base64-encoded, stored in etcd. Better than hardcoding, but not encrypted at rest by default.
2. **External Secrets Operator**: Syncs secrets from AWS Secrets Manager or HashiCorp Vault into K8s Secrets.
3. **Sealed Secrets**: Encrypts secrets so they can be safely committed to Git — important for GitOps since everything should be in Git.

For ArgoCD specifically, I'd use Sealed Secrets so that encrypted secrets live in the Git repo alongside the Helm chart. ArgoCD deploys them, and the Sealed Secrets controller decrypts them in the cluster.

---

## Comparison with Other Projects

### Q24: How does this compare to your DeployPilot project?
**A:**

| Aspect | DeployPilot | KubeFlow GitOps |
|--------|-------------|-----------------|
| **Compute** | Single EC2 instance | Kubernetes cluster (pods, replicas) |
| **Deployment** | SSH + docker-compose pull | ArgoCD auto-sync from Git |
| **Scaling** | Manual (change EC2 size) | `replicas: 5` in values.yaml |
| **Self-healing** | Docker restart policy only | K8s recreates pods automatically |
| **Rollback** | Re-deploy old image manually | `helm rollback` or `git revert` |
| **Config** | docker-compose.yml | Helm chart with templated values |
| **Monitoring** | Manually configured Prometheus | kube-prometheus-stack (one command) |

DeployPilot is how most companies start. KubeFlow GitOps is where they evolve to.

---

### Q25: How does this compare to your IncidentIQ project?
**A:**

| Aspect | IncidentIQ | KubeFlow GitOps |
|--------|------------|-----------------|
| **Compute** | Serverless (Lambda) | Containers (Kubernetes) |
| **Scaling** | Automatic (AWS managed) | Declarative (HPA, replicas) |
| **Cost model** | Pay per request | Pay per compute time |
| **CD** | Terraform apply in CI | ArgoCD (GitOps) |
| **Monitoring** | CloudWatch alarms | Prometheus + Grafana |
| **Best for** | Event-driven, low-traffic | Long-running services, microservices |

Together, the three projects show I can work across VMs, serverless, and containers — the three main compute paradigms in cloud engineering.

---

## Troubleshooting

### Q26: A pod is in CrashLoopBackOff. How do you debug it?
**A:** Step by step:

1. `kubectl describe pod <name>` — check Events section for error messages (image pull errors, OOM killed, probe failures)
2. `kubectl logs <name>` — read application logs. Add `--previous` to see logs from the crashed container.
3. Common causes:
   - **OOMKilled**: Container exceeded memory limit. Increase `resources.limits.memory`.
   - **Image not found**: Wrong image name/tag or registry auth issue.
   - **App crash**: Code error — read the logs.
   - **Probe failure**: Health endpoint not responding. Check `initialDelaySeconds` — the app might need more startup time.

4. `kubectl get events --sort-by=.lastTimestamp` — see cluster-wide events for broader issues.

---

### Q27: ArgoCD shows "OutOfSync" but won't auto-sync. What's wrong?
**A:** Common causes:

1. **Sync policy not set**: Check that `syncPolicy.automated` is configured in the Application resource.
2. **Sync error**: Click on the app in ArgoCD UI → see the sync error. Common issues: invalid YAML, missing CRDs, resource quota exceeded.
3. **Git auth**: ArgoCD can't pull from a private repo. Add credentials via `argocd repo add`.
4. **Helm render failure**: ArgoCD renders the Helm chart — if there's a template error, it can't sync. Run `helm template` locally to debug.
5. **Resource conflict**: Another controller owns the resource. Check for `metadata.annotations` conflicts.

In my project, after pushing a change, I sometimes had to wait for ArgoCD's 3-minute poll interval. You can force a refresh by annotating the application: `kubectl annotate app kubeflow-gitops argocd.argoproj.io/refresh=hard --overwrite`

---

### Q28: How do you debug networking issues between services?
**A:** If the gateway can't reach quotes-api:

1. **Check the Service exists**: `kubectl get svc quotes-api` — verify the selector matches the pod labels
2. **DNS resolution**: `kubectl exec gateway-pod -- nslookup quotes-api` — verify K8s DNS resolves the name
3. **Direct pod connectivity**: `kubectl exec gateway-pod -- curl http://quotes-api:5000/health` — test from inside a pod
4. **Check endpoints**: `kubectl get endpoints quotes-api` — verify pods are registered. If empty, the Service selector doesn't match any pods.
5. **Network Policies**: Check if any NetworkPolicy is blocking traffic between namespaces or pods.

The most common issue is a label mismatch — the Service `selector` must exactly match the pod `labels`.
