# Part 7: Linux-to-Kubernetes Complete Mapping

> Every Kubernetes concept is a Linux primitive wrapped in a YAML API.

## Table of Contents
- [The Grand Mapping](#the-grand-mapping)
- [Node = Linux Server](#node--linux-server)
- [Pod = Namespaced Process Group](#pod--namespaced-process-group)
- [Service = iptables DNAT Rules](#service--iptables-dnat-rules)
- [Ingress = Reverse Proxy](#ingress--reverse-proxy)
- [Volumes = Mounts](#volumes--mounts)
- [ConfigMap/Secret = Files](#configmapsecret--files)
- [RBAC = Linux Users/Groups + Permissions](#rbac--linux-usersgroups--permissions)
- [NetworkPolicy = iptables Filter Rules](#networkpolicy--iptables-filter-rules)
- [Scheduling = Process Scheduling](#scheduling--process-scheduling)
- [Debugging K8s with Linux Tools](#debugging-k8s-with-linux-tools)

---

## The Grand Mapping

```
┌───────────────────────────────────────────────────────────────────┐
│                    KUBERNETES ABSTRACTION LAYER                    │
├───────────────────┬───────────────────────────────────────────────┤
│ K8s Concept       │ Linux Foundation                              │
├───────────────────┼───────────────────────────────────────────────┤
│ Node              │ Linux server (kernel + systemd + kubelet)     │
│ Pod               │ Group of processes sharing namespaces         │
│ Container         │ Process + namespaces + cgroups + overlayfs    │
│ Service (ClusterIP)│ iptables DNAT rules                          │
│ Service (NodePort)│ iptables DNAT on all nodes                    │
│ Service (LB)      │ Cloud LB → NodePort → iptables → Pod         │
│ Ingress           │ nginx/envoy reverse proxy process             │
│ CNI               │ veth pairs + bridges + routes (+ VXLAN)      │
│ PersistentVolume  │ mount + fstab entry                           │
│ ConfigMap         │ File mounted into container                   │
│ Secret            │ tmpfs file mounted into container             │
│ SecurityContext   │ uid/gid + capabilities + seccomp              │
│ ResourceLimits    │ cgroup cpu.max + memory.max                   │
│ ResourceRequests  │ cgroup cpu.weight + memory.min                │
│ NetworkPolicy     │ iptables/eBPF filter rules                    │
│ DaemonSet         │ systemd service (one per node)                │
│ CronJob           │ cron job                                      │
│ Init Container    │ Shell script that runs before main process    │
│ Liveness Probe    │ Health check script/command                   │
│ PriorityClass     │ nice value / scheduling priority              │
│ Namespace (K8s)   │ Not the same as Linux namespaces! (RBAC scope)│
│ Helm              │ Package manager (apt/yum for K8s)             │
│ etcd              │ /etc/ directory (configuration store)         │
│ kubelet           │ systemd service managing containers           │
│ kube-proxy        │ iptables rule manager                         │
│ CoreDNS           │ /etc/resolv.conf + DNS server                 │
└───────────────────┴───────────────────────────────────────────────┘
```

---

## Node = Linux Server

```
K8s Node
┌──────────────────────────────────────────────────┐
│  Linux Server                                     │
│                                                   │
│  Kernel: manages hardware, processes, memory      │
│  │                                                │
│  systemd (PID 1)                                  │
│  ├── kubelet.service     ← K8s agent              │
│  ├── containerd.service  ← Container runtime      │
│  ├── kube-proxy          ← iptables manager       │
│  ├── sshd                ← Node access            │
│  └── journald            ← Log collection         │
│                                                   │
│  Required kernel config:                          │
│  ├── net.ipv4.ip_forward = 1                      │
│  ├── br_netfilter module loaded                   │
│  └── overlay module loaded                        │
│                                                   │
│  Required paths:                                  │
│  ├── /var/lib/kubelet/    ← kubelet data          │
│  ├── /var/lib/containerd/ ← container data        │
│  ├── /etc/kubernetes/     ← K8s config            │
│  ├── /opt/cni/bin/        ← CNI plugins           │
│  └── /var/log/pods/       ← Pod logs              │
└──────────────────────────────────────────────────┘
```

### Debug a Node

```bash
# On the K8s node:
# 1. Check kubelet
systemctl status kubelet
journalctl -u kubelet -f --no-pager | tail -50

# 2. Check container runtime
systemctl status containerd
crictl ps                    # List running containers
crictl pods                  # List pods

# 3. Check kernel requirements
lsmod | grep -E "br_netfilter|overlay"
sysctl net.ipv4.ip_forward
sysctl net.bridge.bridge-nf-call-iptables

# 4. Check resources
free -h                      # Memory
df -h                        # Disk
top -bn1 | head -5           # CPU load

# 5. Check networking
ip addr show
ip route show
iptables -t nat -L KUBE-SERVICES -n | head
```

---

## Pod = Namespaced Process Group

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: my-pod
spec:
  containers:
  - name: app
    image: nginx
    ports:
    - containerPort: 80
  - name: sidecar
    image: fluentd
```

### What Actually Happens

```
Pod "my-pod" on a node:

  Shared Network Namespace (same IP: 10.244.0.5)
  ┌──────────────────────────────────────────┐
  │                                          │
  │  Container "app"    Container "sidecar"  │
  │  ┌───────────────┐ ┌───────────────────┐ │
  │  │ PID NS: own   │ │ PID NS: own       │ │
  │  │ MNT NS: own   │ │ MNT NS: own       │ │
  │  │ nginx (PID 1) │ │ fluentd (PID 1)   │ │
  │  │ :80           │ │ :24224            │ │
  │  │               │ │                   │ │
  │  │ cgroup:       │ │ cgroup:           │ │
  │  │  cpu: 500m    │ │  cpu: 100m        │ │
  │  │  mem: 256Mi   │ │  mem: 128Mi       │ │
  │  └───────────────┘ └───────────────────┘ │
  │                                          │
  │  Shared: NET namespace, IPC namespace    │
  │  Shared: localhost (127.0.0.1)           │
  │  app can curl localhost:24224 → sidecar  │
  │                                          │
  └──────────────────────────────────────────┘
         │
         │ veth pair
         ▼
  ┌──────────────┐
  │ cni0 bridge  │
  └──────────────┘
```

### Debug a Pod with Linux Tools

```bash
# Get the container's PID on the node
CONTAINER_ID=$(crictl ps --name app -q)
CONTAINER_PID=$(crictl inspect $CONTAINER_ID | jq '.info.pid')

# Enter the container's namespaces
sudo nsenter -t $CONTAINER_PID -n ip addr show      # Network
sudo nsenter -t $CONTAINER_PID -n ss -tlnp           # Ports
sudo nsenter -t $CONTAINER_PID -n iptables -L -n     # Firewall
sudo nsenter -t $CONTAINER_PID -p -m ps aux           # Processes

# Check cgroup limits
cat /proc/$CONTAINER_PID/cgroup
# → /kubepods.slice/kubepods-burstable.slice/kubepods-burstable-pod<UID>/...

# Check actual resource usage vs limits
CGROUP_PATH=$(cat /proc/$CONTAINER_PID/cgroup | cut -d: -f3)
cat /sys/fs/cgroup${CGROUP_PATH}/memory.current
cat /sys/fs/cgroup${CGROUP_PATH}/memory.max
cat /sys/fs/cgroup${CGROUP_PATH}/cpu.max
```

---

## Service = iptables DNAT Rules

```yaml
apiVersion: v1
kind: Service
metadata:
  name: my-service
spec:
  selector:
    app: my-app
  ports:
  - port: 80
    targetPort: 8080
  type: ClusterIP    # Virtual IP: 10.96.45.123
```

### Linux Implementation

```bash
# What kube-proxy creates:
sudo iptables -t nat -L KUBE-SERVICES -n | grep my-service
# -A KUBE-SERVICES -d 10.96.45.123/32 -p tcp --dport 80
#    -j KUBE-SVC-XXXXXXXX

sudo iptables -t nat -L KUBE-SVC-XXXXXXXX -n
# Random load balancing across pod endpoints:
# -A KUBE-SVC-XXXXXXXX -m statistic --mode random --probability 0.333
#    -j KUBE-SEP-AAAA    (→ Pod 1: 10.244.0.5:8080)
# -A KUBE-SVC-XXXXXXXX -m statistic --mode random --probability 0.500
#    -j KUBE-SEP-BBBB    (→ Pod 2: 10.244.1.3:8080)
# -A KUBE-SVC-XXXXXXXX
#    -j KUBE-SEP-CCCC    (→ Pod 3: 10.244.2.7:8080)

# Each KUBE-SEP does DNAT:
sudo iptables -t nat -L KUBE-SEP-AAAA -n
# -A KUBE-SEP-AAAA -p tcp
#    -j DNAT --to-destination 10.244.0.5:8080
```

```
Request flow:

  Client (10.244.0.10)
     │
     │ dst: 10.96.45.123:80  (Service ClusterIP)
     ▼
  iptables PREROUTING (nat table)
     │
     │ DNAT: 10.96.45.123:80 → 10.244.0.5:8080
     ▼
  Routing decision
     │
     │ Forward to pod's network namespace
     ▼
  Pod (10.244.0.5:8080) receives the request
```

---

## Ingress = Reverse Proxy

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: my-ingress
spec:
  rules:
  - host: app.example.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: my-service
            port:
              number: 80
```

### Linux Equivalent

```
# An Ingress controller is just nginx (or envoy) running as a pod:

Internet → LoadBalancer → NodePort → Ingress Controller Pod
                                           │
                                     ┌─────┴──────┐
                                     │   nginx     │
                                     │             │
                                     │  server {   │
                                     │    server_name app.example.com; │
                                     │    location / {                 │
                                     │      proxy_pass http://my-service; │
                                     │    }                            │
                                     │  }          │
                                     └─────────────┘
```

---

## Volumes = Mounts

```yaml
# K8s Volume Types → Linux Equivalents
volumes:
- name: config
  configMap:           # → mount file from configmap
    name: app-config

- name: secrets
  secret:              # → tmpfs mount (RAM, never on disk)
    secretName: app-secrets

- name: temp
  emptyDir: {}         # → mount -t tmpfs (or directory on node)

- name: temp-ram
  emptyDir:
    medium: Memory     # → mount -t tmpfs -o size=100Mi

- name: data
  persistentVolumeClaim:
    claimName: my-pvc  # → mount /dev/sdb1 /data (from fstab-like PV)

- name: host
  hostPath:            # → mount --bind /host/path /container/path
    path: /var/log
```

---

## ConfigMap/Secret = Files

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
data:
  config.yml: |
    database:
      host: postgres
      port: 5432
  LOG_LEVEL: "info"
```

### What Happens at Linux Level

```bash
# ConfigMap mounted as files:
# kubelet writes the config data to the node
# Then bind-mounts it into the container's mount namespace

# Inside the container:
ls -la /etc/config/
# config.yml → ..data/config.yml → ..2024_01_15/config.yml
# Symlinks! Allows atomic updates.

# Secret mounted as tmpfs (never touches disk):
mount | grep secret
# tmpfs on /var/run/secrets/kubernetes.io/serviceaccount type tmpfs (ro)
```

---

## RBAC = Linux Users/Groups + Permissions

```
Linux Permission Model:
  User (UID)  → owns files, runs processes
  Group (GID) → shared permissions
  chmod       → read/write/execute per user/group/other

K8s RBAC Model:
  ServiceAccount → identity of a pod
  Role           → set of permissions (get, list, create pods)
  RoleBinding    → links ServiceAccount to Role
```

```yaml
# Role = "what permissions" (like chmod settings)
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: pod-reader
rules:
- apiGroups: [""]
  resources: ["pods"]
  verbs: ["get", "list", "watch"]    # Like: r-- (read only)

---
# RoleBinding = "who gets the permissions" (like chown)
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: read-pods
subjects:
- kind: ServiceAccount
  name: my-app
roleRef:
  kind: Role
  name: pod-reader
```

---

## NetworkPolicy = iptables Filter Rules

```yaml
# K8s NetworkPolicy
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-frontend
spec:
  podSelector:
    matchLabels:
      app: backend
  ingress:
  - from:
    - podSelector:
        matchLabels:
          app: frontend
    ports:
    - port: 8080

# Linux equivalent (conceptual):
# iptables -A FORWARD -s <frontend-pod-IPs> -d <backend-pod-IPs>
#          -p tcp --dport 8080 -j ACCEPT
# iptables -A FORWARD -d <backend-pod-IPs> -j DROP
```

---

## Scheduling = Process Scheduling

| Linux | K8s |
|-------|-----|
| `nice -n -10 process` | `priorityClassName: high-priority` |
| CPU affinity (`taskset`) | `nodeSelector`, `nodeAffinity` |
| cgroup cpu.weight | `resources.requests.cpu` |
| OOM score adjust | QoS class (Guaranteed/Burstable/BestEffort) |

```yaml
# K8s Pod Priority (like nice values)
apiVersion: scheduling.k8s.io/v1
kind: PriorityClass
metadata:
  name: high-priority
value: 1000000                    # Higher = more important
globalDefault: false
description: "Critical workloads"

---
apiVersion: v1
kind: Pod
spec:
  priorityClassName: high-priority  # Like nice -n -20
  nodeSelector:
    disktype: ssd                   # Like CPU affinity
  containers:
  - name: app
    resources:
      requests:
        cpu: "1"                    # Guaranteed CPU share
        memory: "1Gi"              # Guaranteed memory
```

---

## Debugging K8s with Linux Tools

### Cheat Sheet: K8s Problem → Linux Debug

| K8s Symptom | Linux Debug Command | What to Look For |
|-------------|-------------------|------------------|
| Pod OOMKilled | `dmesg \| grep -i oom` on node | Which process was killed, memory usage |
| Pod CrashLoopBackOff | `journalctl -u kubelet` on node | Container exit code, restart reason |
| Node NotReady | `systemctl status kubelet` | kubelet service crashed |
| Service not reachable | `iptables -t nat -L KUBE-SERVICES -n` | Missing DNAT rules |
| Pod can't reach external | `iptables -t nat -L POSTROUTING -n` | Missing MASQUERADE rule |
| DNS resolution fails | `nsenter -t <pid> -n nslookup kubernetes` | CoreDNS connectivity |
| Slow networking | `tcpdump -i cni0` on node | Packet drops, retransmissions |
| Disk pressure eviction | `df -h` on node | Full filesystem |
| High CPU throttling | `cat cpu.stat` in cgroup | `nr_throttled` count |
| Container won't start | `crictl logs <container-id>` | App-level errors |

### Step-by-Step Node Debugging

```bash
# 1. SSH to the problematic node
ssh node-01

# 2. Check kubelet
systemctl status kubelet
journalctl -u kubelet --since "5 min ago" | grep -i error

# 3. Check container runtime
systemctl status containerd
crictl ps -a | grep -v Running

# 4. Check system resources
free -h
df -h
top -bn1 | head -20

# 5. Check networking
ip route show
iptables -t nat -L -n | wc -l    # Large number = many services, normal
ss -tlnp | grep -E "6443|10250"  # API server, kubelet ports

# 6. Check for kernel issues
dmesg | tail -50
dmesg | grep -i -E "oom|error|fail|panic"

# 7. Check DNS
nslookup kubernetes.default.svc.cluster.local 10.96.0.10

# 8. Check specific pod
CONTAINER_PID=$(crictl inspect $(crictl ps -q --name my-app) | jq '.info.pid')
nsenter -t $CONTAINER_PID -n ss -tlnp
nsenter -t $CONTAINER_PID -n ip route show
cat /proc/$CONTAINER_PID/cgroup
```

---

**Previous**: [← Part 6 - Containers & Linux Internals](06-containers-internals.md) | **Next**: [Part 8 - DevOps Pipelines →](08-devops-pipelines.md)
