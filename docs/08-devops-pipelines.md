# Part 8: DevOps Pipelines

## Table of Contents
- [DevOps Pipeline Overview](#devops-pipeline-overview)
- [Git Fundamentals](#git-fundamentals)
- [CI/CD Pipeline Design](#cicd-pipeline-design)
- [GitHub Actions](#github-actions)
- [Container Registry Workflow](#container-registry-workflow)
- [Infrastructure as Code (IaC)](#infrastructure-as-code-iac)
- [GitOps with ArgoCD](#gitops-with-argocd)
- [Monitoring & Observability](#monitoring--observability)
- [Log Management](#log-management)
- [Security in the Pipeline](#security-in-the-pipeline)
- [Complete Pipeline Example](#complete-pipeline-example)

---

## DevOps Pipeline Overview

```
┌──────┐  ┌───────┐  ┌───────┐  ┌─────────┐  ┌──────────┐  ┌─────────┐
│ Code │──│ Build │──│ Test  │──│ Package │──│  Deploy  │──│ Monitor │
│      │  │       │  │       │  │         │  │          │  │         │
│ git  │  │ make  │  │pytest │  │ docker  │  │ kubectl  │  │Prometheus│
│ PR   │  │ npm   │  │jest   │  │ build   │  │ helm     │  │ Grafana │
│      │  │ go    │  │go test│  │ push    │  │ argocd   │  │ alerts  │
└──────┘  └───────┘  └───────┘  └─────────┘  └──────────┘  └─────────┘

     └────── CI (Continuous Integration) ──────┘  └── CD (Continuous Delivery) ──┘

Linux Foundation:
  │ git = file tracking     │ make = process execution   │ systemd = service mgmt
  │ SSH = secure transport  │ bash = automation           │ syslog = logging
  │ diff/patch = changes    │ tar/gzip = archiving        │ /proc = monitoring
```

---

## Git Fundamentals

```bash
# === Setup ===
git config --global user.name "Your Name"
git config --global user.email "you@example.com"

# === Daily Workflow ===
git status                           # Current state
git diff                             # Unstaged changes
git diff --staged                    # Staged changes
git add -p                           # Stage interactively (review each hunk)
git commit -m "feat: add user auth"  # Commit with message
git push origin feature-branch       # Push to remote

# === Branching Strategy ===
git checkout -b feature/auth         # Create feature branch
git checkout main                    # Switch to main
git merge feature/auth               # Merge feature
git rebase main                      # Rebase onto main (cleaner history)

# === Useful Commands ===
git log --oneline --graph --all      # Visual history
git stash                            # Temporarily shelve changes
git stash pop                        # Restore shelved changes
git cherry-pick abc123               # Apply specific commit
git bisect start                     # Binary search for bug introduction
git blame file.txt                   # Who changed each line

# === Hooks (automation triggers) ===
ls .git/hooks/
# pre-commit   → Run linters before commit
# pre-push     → Run tests before push
# commit-msg   → Validate commit message format

# Example pre-commit hook
cat > .git/hooks/pre-commit << 'EOF'
#!/bin/bash
echo "Running linter..."
make lint || exit 1
echo "Running unit tests..."
make test-unit || exit 1
EOF
chmod +x .git/hooks/pre-commit
```

### Commit Message Convention

```
type(scope): short description

Types:
  feat:     New feature
  fix:      Bug fix
  docs:     Documentation
  style:    Formatting (no code change)
  refactor: Code restructuring
  test:     Adding tests
  chore:    Maintenance (deps, CI config)
  perf:     Performance improvement

Examples:
  feat(auth): add JWT token refresh
  fix(api): handle null response from payment service
  chore(deps): upgrade Go to 1.22
```

---

## CI/CD Pipeline Design

### Pipeline Stages

```
┌─────────────────────────────────────────────────────────────┐
│                     CI PIPELINE                              │
├────────────┬────────────┬────────────┬──────────────────────┤
│  Checkout  │   Build    │    Test    │    Package           │
│            │            │            │                      │
│  git clone │  go build  │  go test   │  docker build        │
│            │  npm build │  pytest    │  docker push         │
│            │  make      │  lint      │  helm package        │
│            │            │  SAST scan │                      │
│            │            │  coverage  │                      │
├────────────┴────────────┴────────────┴──────────────────────┤
│                     CD PIPELINE                              │
├────────────┬────────────┬────────────┬──────────────────────┤
│  Deploy    │  Verify    │  Promote   │    Monitor           │
│  (staging) │            │ (prod)     │                      │
│            │  smoke     │            │  health checks       │
│  kubectl   │  tests     │  approval  │  metrics             │
│  helm      │  e2e tests │  gate      │  alerts              │
│  argocd    │            │  canary    │  rollback if needed  │
└────────────┴────────────┴────────────┴──────────────────────┘
```

---

## GitHub Actions

### Basic CI Pipeline

```yaml
# .github/workflows/ci.yml
name: CI Pipeline

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

env:
  REGISTRY: ghcr.io
  IMAGE_NAME: ${{ github.repository }}

jobs:
  # Job 1: Lint and Test
  test:
    runs-on: ubuntu-latest    # ← This is a Linux VM!
    steps:
    - uses: actions/checkout@v4

    - name: Set up Go
      uses: actions/setup-go@v5
      with:
        go-version: '1.22'

    - name: Lint
      run: |
        go vet ./...
        golangci-lint run

    - name: Test
      run: |
        go test -v -race -coverprofile=coverage.out ./...
        go tool cover -func=coverage.out

    - name: Upload coverage
      uses: actions/upload-artifact@v4
      with:
        name: coverage
        path: coverage.out

  # Job 2: Build and Push Image
  build:
    needs: test              # Depends on test passing
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    steps:
    - uses: actions/checkout@v4

    - name: Log in to Container Registry
      uses: docker/login-action@v3
      with:
        registry: ${{ env.REGISTRY }}
        username: ${{ github.actor }}
        password: ${{ secrets.GITHUB_TOKEN }}

    - name: Build and push Docker image
      uses: docker/build-push-action@v5
      with:
        context: .
        push: ${{ github.event_name != 'pull_request' }}
        tags: |
          ${{ env.REGISTRY }}/${{ env.IMAGE_NAME }}:${{ github.sha }}
          ${{ env.REGISTRY }}/${{ env.IMAGE_NAME }}:latest

  # Job 3: Deploy to Staging
  deploy-staging:
    needs: build
    runs-on: ubuntu-latest
    if: github.ref == 'refs/heads/main'
    environment: staging      # Requires environment approval
    steps:
    - uses: actions/checkout@v4

    - name: Set up kubectl
      uses: azure/setup-kubectl@v3

    - name: Configure kubeconfig
      run: |
        mkdir -p $HOME/.kube
        echo "${{ secrets.KUBE_CONFIG }}" | base64 -d > $HOME/.kube/config

    - name: Deploy to staging
      run: |
        kubectl set image deployment/myapp \
          myapp=${{ env.REGISTRY }}/${{ env.IMAGE_NAME }}:${{ github.sha }} \
          -n staging
        kubectl rollout status deployment/myapp -n staging --timeout=300s

    - name: Run smoke tests
      run: |
        STAGING_URL=$(kubectl get svc myapp -n staging -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
        curl -f "http://$STAGING_URL/health" || exit 1
```

### Reusable Workflow for K8s Deploy

```yaml
# .github/workflows/deploy.yml
name: Deploy to K8s

on:
  workflow_call:
    inputs:
      environment:
        required: true
        type: string
      image-tag:
        required: true
        type: string

jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: ${{ inputs.environment }}
    steps:
    - uses: actions/checkout@v4

    - name: Deploy with Helm
      run: |
        helm upgrade --install myapp ./charts/myapp \
          --namespace ${{ inputs.environment }} \
          --set image.tag=${{ inputs.image-tag }} \
          --set env=${{ inputs.environment }} \
          --wait --timeout 5m
```

---

## Container Registry Workflow

```bash
# === Build optimized image ===

# Multi-stage Dockerfile
cat > Dockerfile << 'DOCKERFILE'
# Stage 1: Build
FROM golang:1.22-alpine AS builder
WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download          # Cache dependencies
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -o /app/server ./cmd/server

# Stage 2: Runtime (minimal)
FROM gcr.io/distroless/static-debian12
COPY --from=builder /app/server /server
USER 65534:65534             # nonroot user
EXPOSE 8080
ENTRYPOINT ["/server"]
DOCKERFILE

# Build
docker build -t myapp:v1.0.0 .

# Tag for registry
docker tag myapp:v1.0.0 ghcr.io/myorg/myapp:v1.0.0

# Push
docker push ghcr.io/myorg/myapp:v1.0.0

# === Scan for vulnerabilities ===
# Trivy scans container images for CVEs
trivy image ghcr.io/myorg/myapp:v1.0.0
```

---

## Infrastructure as Code (IaC)

### Terraform for K8s Infrastructure

```hcl
# main.tf — Provision a K8s cluster
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  backend "s3" {
    bucket = "my-terraform-state"
    key    = "k8s-cluster/terraform.tfstate"
    region = "us-east-1"
  }
}

# EKS Cluster
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.0"

  cluster_name    = "my-cluster"
  cluster_version = "1.29"

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  eks_managed_node_groups = {
    general = {
      instance_types = ["m5.xlarge"]
      min_size       = 2
      max_size       = 10
      desired_size   = 3
    }
  }
}
```

```bash
# Terraform workflow (like apt for infrastructure)
terraform init        # Install providers (like apt update)
terraform plan        # Preview changes (like apt --dry-run)
terraform apply       # Apply changes (like apt install)
terraform destroy     # Tear down (like apt remove)
```

---

## GitOps with ArgoCD

```
┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│  Git Repo    │     │   ArgoCD     │     │  K8s Cluster │
│              │     │              │     │              │
│  manifests/  │────►│  Watches git │────►│  Applies     │
│  values.yaml │     │  for changes │     │  desired     │
│  Chart.yaml  │     │              │     │  state       │
│              │     │  Reconciles  │◄────│              │
│              │     │  drift       │     │  Reports     │
└──────────────┘     └──────────────┘     └──────────────┘

  Developer pushes         ArgoCD detects       Cluster matches
  to git                   diff                 git state
```

### ArgoCD Application

```yaml
# argocd-application.yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: myapp
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/myorg/k8s-manifests
    targetRevision: main
    path: apps/myapp
    helm:
      valueFiles:
      - values-prod.yaml
  destination:
    server: https://kubernetes.default.svc
    namespace: production
  syncPolicy:
    automated:
      prune: true            # Delete resources not in git
      selfHeal: true         # Fix manual changes (drift)
    syncOptions:
    - CreateNamespace=true
```

### Helm Chart Structure

```
charts/myapp/
├── Chart.yaml              # Chart metadata
├── values.yaml             # Default configuration
├── values-staging.yaml     # Staging overrides
├── values-prod.yaml        # Production overrides
└── templates/
    ├── deployment.yaml
    ├── service.yaml
    ├── ingress.yaml
    ├── hpa.yaml
    └── _helpers.tpl
```

```yaml
# templates/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ .Release.Name }}
spec:
  replicas: {{ .Values.replicas }}
  selector:
    matchLabels:
      app: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app: {{ .Release.Name }}
    spec:
      containers:
      - name: app
        image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
        ports:
        - containerPort: {{ .Values.port }}
        resources:
          requests:
            cpu: {{ .Values.resources.requests.cpu }}
            memory: {{ .Values.resources.requests.memory }}
          limits:
            cpu: {{ .Values.resources.limits.cpu }}
            memory: {{ .Values.resources.limits.memory }}
        livenessProbe:
          httpGet:
            path: /health
            port: {{ .Values.port }}
        readinessProbe:
          httpGet:
            path: /ready
            port: {{ .Values.port }}
```

---

## Monitoring & Observability

### The Three Pillars

```
┌──────────────┐    ┌──────────────┐    ┌──────────────┐
│   Metrics    │    │    Logs      │    │   Traces     │
│              │    │              │    │              │
│ Prometheus   │    │  Loki /      │    │  Jaeger /    │
│ + Grafana    │    │  EFK Stack   │    │  Tempo       │
│              │    │              │    │              │
│ "What is     │    │ "What        │    │ "Where did   │
│  happening?" │    │  happened?"  │    │  time go?"   │
└──────────────┘    └──────────────┘    └──────────────┘
```

### Prometheus + Grafana on K8s

```yaml
# Prometheus ServiceMonitor
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: myapp
spec:
  selector:
    matchLabels:
      app: myapp
  endpoints:
  - port: metrics              # Scrape /metrics endpoint
    interval: 15s

---
# PrometheusRule (alerting)
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: myapp-alerts
spec:
  groups:
  - name: myapp
    rules:
    - alert: HighErrorRate
      expr: |
        rate(http_requests_total{status=~"5.."}[5m])
        / rate(http_requests_total[5m]) > 0.05
      for: 5m
      labels:
        severity: critical
      annotations:
        summary: "High error rate on {{ $labels.instance }}"
```

### Linux-Level Monitoring

```bash
# === CPU ===
top -bn1 | head -5                    # Load average, CPU usage
mpstat -P ALL 1                        # Per-CPU stats
cat /proc/loadavg                      # Load average

# === Memory ===
free -h                                # Memory summary
cat /proc/meminfo | head -10           # Detailed memory
vmstat 1 5                             # Virtual memory stats

# === Disk ===
iostat -x 1 5                          # Disk I/O stats
iotop                                  # Per-process I/O

# === Network ===
ss -s                                  # Connection summary
sar -n DEV 1 5                         # Network throughput
cat /proc/net/dev                      # Interface counters

# === Processes ===
ps aux --sort=-%cpu | head             # Top CPU consumers
ps aux --sort=-%mem | head             # Top memory consumers

# === Node Exporter Equivalent ===
# These are the same metrics Prometheus node_exporter collects:
cat /proc/stat          # CPU time
cat /proc/meminfo       # Memory
cat /proc/net/dev       # Network I/O
cat /proc/diskstats     # Disk I/O
cat /proc/loadavg       # Load
```

---

## Log Management

### Linux Logging Architecture

```
Application → stdout/stderr → Container Runtime → /var/log/pods/
                                    │
                              journald (systemd)
                                    │
                              /var/log/journal/

On K8s node:
/var/log/pods/<namespace>_<pod-name>_<pod-uid>/<container>/0.log
```

```bash
# === System Logs ===
journalctl -u kubelet --since "1 hour ago"  # kubelet logs
journalctl -p err --since today              # All errors today
journalctl -f                                # Follow all logs

# === K8s Logs ===
kubectl logs pod-name                        # Container stdout
kubectl logs pod-name -c sidecar             # Specific container
kubectl logs pod-name --previous             # Previous crash
kubectl logs -l app=myapp --all-containers   # All pods with label
kubectl logs deploy/myapp -f                 # Follow deployment logs

# === Node-level log access ===
ls /var/log/pods/
tail -f /var/log/pods/default_myapp-*/app/0.log

# === Log aggregation with Loki (lightweight) ===
# Promtail agent runs as DaemonSet on each node
# Reads /var/log/pods/* and ships to Loki
# Query in Grafana with LogQL:
#   {namespace="production", app="myapp"} |= "error"
```

---

## Security in the Pipeline

### Shift-Left Security

```
┌─────────────────────────────────────────────────────────────┐
│                    SECURITY AT EVERY STAGE                    │
├──────────┬──────────┬──────────┬──────────┬─────────────────┤
│  Code    │  Build   │  Deploy  │ Runtime  │ Monitor         │
│          │          │          │          │                 │
│  SAST    │ Image    │ Admission│ seccomp  │ Falco           │
│  secrets │ scanning │ control  │ AppArmor │ audit logs      │
│  scan    │ SBOM     │ OPA/Kyverno network │ anomaly         │
│  lint    │ signing  │ RBAC     │ policies │ detection       │
└──────────┴──────────┴──────────┴──────────┴─────────────────┘
```

```yaml
# Kyverno Policy: Enforce security best practices
apiVersion: kyverno.io/v1
kind: ClusterPolicy
metadata:
  name: require-security-context
spec:
  validationFailureAction: Enforce
  rules:
  - name: require-run-as-non-root
    match:
      resources:
        kinds:
        - Pod
    validate:
      message: "Containers must not run as root"
      pattern:
        spec:
          containers:
          - securityContext:
              runAsNonRoot: true

  - name: require-resource-limits
    match:
      resources:
        kinds:
        - Pod
    validate:
      message: "CPU and memory limits are required"
      pattern:
        spec:
          containers:
          - resources:
              limits:
                memory: "?*"
                cpu: "?*"
```

---

## Complete Pipeline Example

### End-to-End: Code → Production

```yaml
# .github/workflows/complete-pipeline.yml
name: Complete Pipeline

on:
  push:
    branches: [main]
  pull_request:

jobs:
  # ── Stage 1: Code Quality ──
  lint-and-test:
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v4
    - uses: actions/setup-go@v5
      with: { go-version: '1.22' }

    - name: Lint
      run: golangci-lint run ./...

    - name: Unit Tests
      run: go test -race -coverprofile=coverage.out ./...

    - name: Security Scan (SAST)
      run: gosec ./...

  # ── Stage 2: Build & Push ──
  build:
    needs: lint-and-test
    runs-on: ubuntu-latest
    outputs:
      image-tag: ${{ steps.meta.outputs.version }}
    steps:
    - uses: actions/checkout@v4

    - name: Docker meta
      id: meta
      uses: docker/metadata-action@v5
      with:
        images: ghcr.io/${{ github.repository }}
        tags: type=sha

    - name: Build and push
      uses: docker/build-push-action@v5
      with:
        push: ${{ github.ref == 'refs/heads/main' }}
        tags: ${{ steps.meta.outputs.tags }}

    - name: Scan image for CVEs
      run: trivy image --exit-code 1 --severity HIGH,CRITICAL ${{ steps.meta.outputs.tags }}

  # ── Stage 3: Deploy Staging ──
  deploy-staging:
    needs: build
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    environment: staging
    steps:
    - uses: actions/checkout@v4
    - name: Deploy
      run: |
        helm upgrade --install myapp ./charts/myapp \
          -n staging \
          --set image.tag=${{ needs.build.outputs.image-tag }}
    - name: Smoke test
      run: ./scripts/smoke-test.sh staging

  # ── Stage 4: Deploy Production ──
  deploy-prod:
    needs: deploy-staging
    runs-on: ubuntu-latest
    environment: production         # Requires manual approval
    steps:
    - uses: actions/checkout@v4
    - name: Deploy
      run: |
        helm upgrade --install myapp ./charts/myapp \
          -n production \
          --set image.tag=${{ needs.build.outputs.image-tag }} \
          --set replicas=3
    - name: Verify
      run: |
        kubectl rollout status deploy/myapp -n production --timeout=5m
        ./scripts/smoke-test.sh production
```

---

**Previous**: [← Part 7 - Linux-to-K8s Mapping](07-linux-to-k8s.md) | **Home**: [README](../README.md)
