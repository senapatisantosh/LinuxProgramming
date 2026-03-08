# Linux → Kubernetes → DevOps Mind Map

A visual guide showing how every concept connects.

---

## Master Mind Map

```
                            ┌─────────────────────────────────────┐
                            │         YOU (Staff Engineer)         │
                            └──────────────┬──────────────────────┘
                                           │
                    ┌──────────────────────┬┴┬──────────────────────┐
                    │                      │ │                      │
                    ▼                      ▼ ▼                      ▼
          ┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐
          │  LINUX CORE     │    │  NETWORKING     │    │  AUTOMATION     │
          │                 │    │                 │    │                 │
          │  ├ Kernel       │    │  ├ TCP/IP Stack │    │  ├ Bash         │
          │  ├ Filesystem   │    │  ├ DNS          │    │  ├ Pipes        │
          │  ├ Processes    │    │  ├ iptables     │    │  ├ cron         │
          │  ├ Permissions  │    │  ├ Namespaces   │    │  ├ systemd      │
          │  └ systemd      │    │  ├ Bridges      │    │  └ Git          │
          └────────┬────────┘    │  └ VXLAN        │    └────────┬────────┘
                   │             └────────┬────────┘             │
                   │                      │                      │
                   └──────────────────────┼──────────────────────┘
                                          │
                                          ▼
                             ┌────────────────────────┐
                             │  CONTAINERS            │
                             │                        │
                             │  = namespaces           │
                             │  + cgroups              │
                             │  + overlayfs            │
                             │  + seccomp              │
                             │                        │
                             │  Docker / containerd    │
                             └───────────┬────────────┘
                                         │
                              ┌──────────┴──────────┐
                              ▼                     ▼
                   ┌────────────────────┐ ┌────────────────────┐
                   │  KUBERNETES        │ │  DEVOPS PIPELINE   │
                   │                    │ │                    │
                   │  ├ Pods            │ │  ├ CI (Build/Test) │
                   │  ├ Services        │ │  ├ CD (Deploy)     │
                   │  ├ Ingress         │ │  ├ GitOps          │
                   │  ├ Volumes         │ │  ├ IaC (Terraform) │
                   │  ├ RBAC            │ │  ├ Monitoring      │
                   │  └ Operators       │ │  └ Security        │
                   └────────────────────┘ └────────────────────┘
```

---

## Concept Connection Map

### Linux Kernel → Everything

```
KERNEL
├── Process Scheduler
│   ├── fork()/clone() ──────────► Container creation
│   ├── Signals (SIGTERM) ───────► Pod termination
│   ├── nice values ─────────────► K8s PriorityClass
│   └── cgroups ─────────────────► Resource limits/requests
│
├── Memory Manager
│   ├── Virtual memory ──────────► Container memory isolation
│   ├── OOM Killer ──────────────► Pod OOMKilled status
│   └── tmpfs ───────────────────► emptyDir{medium:Memory}
│
├── Filesystem (VFS)
│   ├── ext4/xfs ────────────────► PV filesystem
│   ├── overlayfs ───────────────► Container image layers
│   ├── mount/bind ──────────────► Volume mounts
│   └── /proc, /sys ─────────────► Container introspection
│
├── Network Stack
│   ├── TCP/IP ──────────────────► Pod-to-pod communication
│   ├── iptables/netfilter ──────► kube-proxy, Services
│   ├── Bridges ─────────────────► CNI (pod connectivity)
│   ├── VXLAN ───────────────────► Overlay networking
│   ├── Network namespaces ──────► Pod network isolation
│   └── DNS resolution ──────────► CoreDNS
│
└── Security
    ├── UID/GID ─────────────────► SecurityContext
    ├── Capabilities ────────────► Pod capabilities
    ├── seccomp ─────────────────► Syscall filtering
    ├── SELinux/AppArmor ────────► Pod security profiles
    └── Namespaces ──────────────► Container isolation
```

### Networking Deep Map

```
LINUX NETWORKING
│
├── Layer 2 (Data Link)
│   ├── MAC addresses ───► ip link show
│   ├── ARP ─────────────► ip neigh show
│   ├── Bridges ─────────► cni0/cbr0 on K8s nodes
│   └── veth pairs ──────► Container ↔ Bridge connection
│
├── Layer 3 (Network)
│   ├── IP addresses ────► ip addr show (Pod IPs: 10.244.x.x)
│   ├── Subnets/CIDR ───► Pod CIDR, Service CIDR
│   ├── Routing ─────────► ip route (per-node pod routes)
│   ├── IP forwarding ──► Required for K8s (sysctl)
│   └── VXLAN/IPIP ─────► Cross-node pod communication
│
├── Layer 4 (Transport)
│   ├── TCP ─────────────► Most K8s services
│   ├── UDP ─────────────► CoreDNS, some workloads
│   ├── Ports ───────────► containerPort, NodePort
│   ├── Sockets ─────────► ss -tlnp
│   └── conntrack ───────► Connection tracking for Services
│
├── Firewall (netfilter/iptables)
│   ├── PREROUTING ──────► Service DNAT (ClusterIP → Pod)
│   ├── INPUT ───────────► Host-level firewalling
│   ├── FORWARD ─────────► NetworkPolicy enforcement
│   ├── OUTPUT ──────────► Local traffic rules
│   ├── POSTROUTING ─────► SNAT/Masquerade (Pod → External)
│   └── Chains ──────────► KUBE-SERVICES, KUBE-SEP-*
│
└── DNS
    ├── /etc/resolv.conf ► nameserver 10.96.0.10 (CoreDNS)
    ├── /etc/hosts ──────► Static entries
    ├── Search domains ──► .svc.cluster.local
    └── Resolution ──────► my-svc → my-svc.ns.svc.cluster.local
```

### Container Internals Map

```
CONTAINER = Process + Isolation
│
├── NAMESPACES (what you can SEE)
│   ├── PID NS ──────► Own process tree (PID 1 = entrypoint)
│   │   └── K8s: Each container has own PID NS
│   │       Pod containers share via shareProcessNamespace
│   │
│   ├── NET NS ──────► Own network stack (IP, ports, routes)
│   │   └── K8s: All containers in pod SHARE network NS
│   │       That's why localhost works between containers!
│   │
│   ├── MNT NS ──────► Own filesystem view
│   │   └── K8s: Each container has own MNT NS
│   │       volumeMounts bridge between them
│   │
│   ├── UTS NS ──────► Own hostname
│   │   └── K8s: spec.hostname
│   │
│   ├── IPC NS ──────► Own shared memory
│   │   └── K8s: Containers in pod share IPC NS
│   │
│   └── USER NS ─────► UID/GID mapping
│       └── K8s: runAsUser, runAsGroup
│
├── CGROUPS (what you can USE)
│   ├── cpu.max ─────► resources.limits.cpu
│   ├── cpu.weight ──► resources.requests.cpu
│   ├── memory.max ──► resources.limits.memory
│   ├── memory.min ──► resources.requests.memory
│   ├── pids.max ────► PID limits per pod
│   └── io.max ──────► (not directly exposed in K8s)
│
├── OVERLAYFS (what files you HAVE)
│   ├── Lower layers ► Image layers (read-only)
│   ├── Upper layer ─► Container writable layer
│   └── Merged view ─► What the process sees
│
└── SECURITY (what you can DO)
    ├── seccomp ─────► Block dangerous syscalls
    ├── AppArmor ────► File/network access policies
    ├── Capabilities ► Fine-grained root powers
    └── Read-only FS ► readOnlyRootFilesystem: true
```

---

## Learning Path Decision Tree

```
START HERE
│
├── "I'm new to Linux"
│   └── Start: Part 1 (Fundamentals)
│       └── Then: Part 2 (Filesystem) → Part 3 (Processes)
│           └── Then: Part 5 (Shell Scripting)
│               └── You now have Linux proficiency!
│
├── "I know Linux basics, want K8s"
│   └── Start: Part 4 (Networking) ← CRITICAL
│       └── Then: Part 6 (Containers)
│           └── Then: Part 7 (Linux-to-K8s Mapping)
│               └── You now understand K8s internals!
│
├── "I know K8s, need to debug better"
│   └── Start: Part 7 (Debugging section)
│       └── Reference: Networking Cheat Sheet
│           └── Deep dive: Part 4 (iptables, namespaces)
│
├── "I need to build CI/CD"
│   └── Start: Part 8 (DevOps Pipelines)
│       └── Reference: Part 5 (Shell Scripting)
│
└── "I use Windows primarily"
    └── Start: Windows-Linux Bridge guide
        └── Set up WSL2
            └── Then follow path above
```

---

## Quick Reference: "Where Does X Live?"

```
CONCEPT             LINUX LOCATION              K8s LOCATION
─────────           ──────────────              ────────────
Config files        /etc/                       ConfigMap, Secret
Logs                /var/log/                   kubectl logs
Binaries            /usr/bin/, /usr/local/bin/  Container image
Temp files          /tmp/                       emptyDir volume
User data           /home/                      PV/PVC
Service mgmt        systemctl                   kubectl, Helm
Scheduling          cron                        CronJob
DNS                 /etc/resolv.conf            CoreDNS
Firewall            iptables                    NetworkPolicy
Users/Auth          /etc/passwd, PAM            RBAC, ServiceAccount
Process info        /proc/PID/                  kubectl describe pod
Kernel params       /proc/sys/, sysctl          Node configuration
Network config      ip addr, ip route           CNI, Service, Ingress
Mounted storage     /etc/fstab, mount           PV, PVC, StorageClass
Resource limits     cgroups (/sys/fs/cgroup)    resources: in Pod spec
Security policy     SELinux, AppArmor           PodSecurityPolicy/Standard
```

---

## Concept Size Comparison

```
┌─────────────────────────────────────────────────────────────────┐
│  INFRASTRUCTURE                                                  │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │  CLUSTER                                                   │  │
│  │  ┌──────────────────────────────────────────────────────┐  │  │
│  │  │  NODE (Linux Server)                                 │  │  │
│  │  │  ┌────────────────────────────────────────────────┐  │  │  │
│  │  │  │  POD (Namespaced Process Group)                │  │  │  │
│  │  │  │  ┌──────────────────────────────────────────┐  │  │  │  │
│  │  │  │  │  CONTAINER (Process + NS + CG + OFS)     │  │  │  │  │
│  │  │  │  │  ┌──────────────────────────────────────┐│  │  │  │  │
│  │  │  │  │  │  YOUR APPLICATION                    ││  │  │  │  │
│  │  │  │  │  │  (the actual code you wrote)         ││  │  │  │  │
│  │  │  │  │  └──────────────────────────────────────┘│  │  │  │  │
│  │  │  │  └──────────────────────────────────────────┘  │  │  │  │
│  │  │  └────────────────────────────────────────────────┘  │  │  │
│  │  └──────────────────────────────────────────────────────┘  │  │
│  └────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘

Everything between "Your Application" and "Infrastructure"
is built from Linux primitives.
```
