# Part 6: Containers & Linux Internals

> "A container is just a process with three Linux features applied: namespaces, cgroups, and a layered filesystem."

## Table of Contents
- [What Is a Container, Really?](#what-is-a-container-really)
- [Linux Namespaces](#linux-namespaces)
- [Control Groups (cgroups)](#control-groups-cgroups)
- [OverlayFS — Layered Filesystems](#overlayfs--layered-filesystems)
- [Build a Container from Scratch](#build-a-container-from-scratch)
- [Container Runtimes](#container-runtimes)
- [Container Images](#container-images)
- [Docker Deep Dive](#docker-deep-dive)
- [Security: seccomp, AppArmor, Capabilities](#security-seccomp-apparmor-capabilities)
- [K8s Connection](#k8s-connection)

---

## What Is a Container, Really?

```
Virtual Machine                     Container
┌──────────────────────┐           ┌──────────────────────┐
│ App A    │  App B    │           │ App A    │  App B    │
├──────────┤───────────┤           ├──────────┤───────────┤
│ Bins/Libs│ Bins/Libs │           │ Bins/Libs│ Bins/Libs │
├──────────┴───────────┤           ├──────────┴───────────┤
│ Guest OS  │ Guest OS │           │   Container Runtime  │
├───────────┴──────────┤           ├──────────────────────┤
│      Hypervisor      │           │     HOST KERNEL      │
├──────────────────────┤           │  (shared by all      │
│      HOST OS         │           │   containers!)       │
├──────────────────────┤           ├──────────────────────┤
│      Hardware        │           │      Hardware        │
└──────────────────────┘           └──────────────────────┘

VM: Full OS copy per instance      Container: Shared kernel,
    (heavy, slow to start)          isolated processes
                                    (light, starts in ms)
```

A container is a **regular Linux process** with:

| Feature | Linux Primitive | What It Does |
|---------|----------------|--------------|
| Isolation | **Namespaces** | What the process can *see* |
| Resource limits | **cgroups** | What the process can *use* |
| Filesystem | **OverlayFS** | What files the process *has* |
| Security | **seccomp/AppArmor** | What syscalls the process can *make* |

---

## Linux Namespaces

Namespaces control **what a process can see**. Each namespace type isolates a different resource.

### Namespace Types

| Namespace | Flag | Isolates | K8s Impact |
|-----------|------|----------|------------|
| PID | CLONE_NEWPID | Process IDs | Container sees only its own processes |
| NET | CLONE_NEWNET | Network stack | Each pod gets its own IP, ports |
| MNT | CLONE_NEWNS | Mount points | Container has its own filesystem |
| UTS | CLONE_NEWUTS | Hostname | Container has its own hostname |
| IPC | CLONE_NEWIPC | IPC resources | Isolated shared memory |
| USER | CLONE_NEWUSER | User/Group IDs | UID remapping (rootless containers) |
| CGROUP | CLONE_NEWCGROUP | cgroup root | Container sees only its own cgroup |

### Exploring Namespaces

```bash
# See namespaces of PID 1
ls -la /proc/1/ns/
# lrwxrwxrwx 1 root root 0 ... cgroup -> cgroup:[4026531835]
# lrwxrwxrwx 1 root root 0 ... ipc -> ipc:[4026531839]
# lrwxrwxrwx 1 root root 0 ... mnt -> mnt:[4026531840]
# lrwxrwxrwx 1 root root 0 ... net -> net:[4026531992]
# lrwxrwxrwx 1 root root 0 ... pid -> pid:[4026531836]
# lrwxrwxrwx 1 root root 0 ... user -> user:[4026531837]
# lrwxrwxrwx 1 root root 0 ... uts -> uts:[4026531838]

# Compare two processes — same number = same namespace
ls -la /proc/$$/ns/net
ls -la /proc/1/ns/net

# Enter a process's namespaces
sudo nsenter -t <PID> -n ip addr show    # Enter network NS
sudo nsenter -t <PID> -p -m ps aux       # Enter PID + mount NS
sudo nsenter -t <PID> -a bash            # Enter ALL namespaces

# Create a new namespace manually
sudo unshare --pid --mount --fork bash
# You're now in a new PID + mount namespace!
```

### PID Namespace Demo

```bash
# Create isolated PID namespace
sudo unshare --pid --fork --mount-proc bash

# Inside the new namespace:
ps aux
# PID 1 is YOUR bash shell! Not systemd.
# This is exactly what happens inside a container.

echo $$    # PID 1!
exit       # Leave the namespace
```

### Network Namespace Demo

```bash
# Create a network namespace
sudo ip netns add container1

# It has its own network stack
sudo ip netns exec container1 ip addr show
# Only sees loopback — completely isolated!

# Create veth pair to connect it
sudo ip link add veth-host type veth peer name veth-container
sudo ip link set veth-container netns container1
sudo ip addr add 10.200.0.1/24 dev veth-host
sudo ip link set veth-host up
sudo ip netns exec container1 ip addr add 10.200.0.2/24 dev veth-container
sudo ip netns exec container1 ip link set veth-container up
sudo ip netns exec container1 ip link set lo up

# Test connectivity
sudo ip netns exec container1 ping -c 1 10.200.0.1

# Cleanup
sudo ip netns del container1
sudo ip link del veth-host 2>/dev/null
```

> **K8s**: In K8s, all containers in a Pod share the **same network namespace** (same IP, same ports) but have **separate PID and mount namespaces**.

---

## Control Groups (cgroups)

cgroups control **what a process can use** — CPU, memory, I/O, PIDs.

### cgroup v2 (Modern)

```bash
# cgroup v2 hierarchy
ls /sys/fs/cgroup/

# Available controllers
cat /sys/fs/cgroup/cgroup.controllers
# cpu io memory pids

# === Create a cgroup and limit resources ===

# Create cgroup
sudo mkdir /sys/fs/cgroup/my-container

# Set memory limit (100MB)
echo "104857600" | sudo tee /sys/fs/cgroup/my-container/memory.max

# Set CPU limit (25% of one core)
echo "25000 100000" | sudo tee /sys/fs/cgroup/my-container/cpu.max
# quota/period = 25000/100000 = 25%

# Set max PIDs (prevent fork bombs)
echo "100" | sudo tee /sys/fs/cgroup/my-container/pids.max

# Add current shell to the cgroup
echo $$ | sudo tee /sys/fs/cgroup/my-container/cgroup.procs

# Verify
cat /proc/$$/cgroup
# 0::/my-container

# See current usage
cat /sys/fs/cgroup/my-container/memory.current
cat /sys/fs/cgroup/my-container/cpu.stat
cat /sys/fs/cgroup/my-container/pids.current
```

### Memory Limit Demo

```bash
#!/bin/bash
# Demo: What happens when a process exceeds its memory cgroup limit

# Create cgroup with 50MB limit
sudo mkdir -p /sys/fs/cgroup/mem-test
echo "52428800" | sudo tee /sys/fs/cgroup/mem-test/memory.max

# Run a memory-hungry process in that cgroup
sudo bash -c 'echo $$ > /sys/fs/cgroup/mem-test/cgroup.procs && \
  python3 -c "
x = []
while True:
    x.append(b\"A\" * 1024 * 1024)  # Allocate 1MB at a time
    print(f\"Allocated {len(x)} MB\")
" 2>&1' || echo "Process was OOM killed! (exit code: $?)"

# Check kernel logs
dmesg | tail -5 | grep -i "oom\|killed"
# This is EXACTLY what happens when a K8s container exceeds its memory limit

# Cleanup
sudo rmdir /sys/fs/cgroup/mem-test 2>/dev/null
```

---

## OverlayFS — Layered Filesystems

OverlayFS lets you stack multiple directories into a single unified view. This is how container images work.

```
Container Filesystem (what the process sees):
┌──────────────────────────────────────────┐
│              Merged View                 │
│  (read/write overlay of all layers)      │
└──────────────────────────────────────────┘
                    │
        ┌───────────┴───────────┐
        ▼                       ▼
┌───────────────┐     ┌────────────────────┐
│  Upper Layer  │     │   Lower Layers     │
│  (writable)   │     │   (read-only)      │
│               │     │                    │
│ Container     │     │  Layer 3: app code │
│ writes go     │     │  Layer 2: pip deps │
│ here          │     │  Layer 1: python   │
│               │     │  Layer 0: ubuntu   │
└───────────────┘     └────────────────────┘
```

### Hands-On OverlayFS

```bash
# Create layer directories
mkdir -p /tmp/overlay/{lower1,lower2,upper,work,merged}

# Create files in lower layers (read-only image layers)
echo "FROM base image" > /tmp/overlay/lower1/base.txt
echo "APP code" > /tmp/overlay/lower2/app.py
echo "CONFIG" > /tmp/overlay/lower1/config.yml

# Mount overlay
sudo mount -t overlay overlay \
  -o lowerdir=/tmp/overlay/lower2:/tmp/overlay/lower1,\
upperdir=/tmp/overlay/upper,\
workdir=/tmp/overlay/work \
  /tmp/overlay/merged

# See the merged view
ls /tmp/overlay/merged/
# base.txt  app.py  config.yml  ← All files from all layers!

# Write a new file (goes to upper layer only)
echo "new data" > /tmp/overlay/merged/newfile.txt
ls /tmp/overlay/upper/
# newfile.txt  ← Only the upper layer changed

# Modify a lower-layer file (copy-on-write)
echo "modified config" > /tmp/overlay/merged/config.yml
ls /tmp/overlay/upper/
# config.yml  newfile.txt  ← Copy was created in upper layer

# Lower layer is UNTOUCHED
cat /tmp/overlay/lower1/config.yml
# CONFIG  ← Still original!

# Cleanup
sudo umount /tmp/overlay/merged
rm -rf /tmp/overlay
```

> **K8s Connection**: Every container layer is a lower directory. The container's writable layer is the upper directory. This is why container images are immutable and writable layers are ephemeral.

---

## Build a Container from Scratch

Let's combine namespaces, cgroups, and overlayfs to build a container manually.

```bash
#!/bin/bash
# build-container.sh — A container from scratch
# Must run as root

set -e

ROOTFS="/tmp/mini-container"

echo "=== Step 1: Create a minimal root filesystem ==="
mkdir -p "$ROOTFS"/{bin,proc,sys,dev,etc,tmp}

# Copy busybox as our only binary
cp $(which busybox) "$ROOTFS/bin/"

# Create symlinks for common commands
for cmd in sh ls cat echo ps mount mkdir; do
    ln -sf busybox "$ROOTFS/bin/$cmd"
done

# Create minimal /etc files
echo "root:x:0:0:root:/:/bin/sh" > "$ROOTFS/etc/passwd"
echo "root:x:0:" > "$ROOTFS/etc/group"
echo "mini-container" > "$ROOTFS/etc/hostname"

echo "=== Step 2: Create cgroup with limits ==="
CGROUP="/sys/fs/cgroup/mini-container"
mkdir -p "$CGROUP"
echo "52428800" > "$CGROUP/memory.max"      # 50MB memory
echo "25000 100000" > "$CGROUP/cpu.max"     # 25% CPU
echo "50" > "$CGROUP/pids.max"              # Max 50 processes

echo "=== Step 3: Launch isolated process ==="
# unshare creates new namespaces
# --pid: new PID namespace (process sees itself as PID 1)
# --net: new network namespace (isolated network)
# --mount: new mount namespace (isolated mounts)
# --uts: new UTS namespace (own hostname)
# --fork: fork before exec (required for PID namespace)
# --mount-proc: mount /proc for the new PID namespace

echo "Entering container... (type 'exit' to leave)"
unshare --pid --net --mount --uts --fork \
    bash -c "
    # Set hostname
    hostname mini-container

    # Pivot into our rootfs
    mount --bind $ROOTFS $ROOTFS
    cd $ROOTFS
    mkdir -p .old_root
    pivot_root . .old_root

    # Mount essential filesystems
    mount -t proc proc /proc
    mount -t sysfs sysfs /sys
    mount -t tmpfs tmpfs /tmp

    # Unmount old root
    umount -l /.old_root
    rmdir /.old_root

    # Add our process to the cgroup
    echo \$\$ > $CGROUP/cgroup.procs

    echo '=== You are now inside a container! ==='
    echo \"Hostname: \$(hostname)\"
    echo \"PID: \$\$\"
    /bin/sh
    " 2>/dev/null || true

echo "=== Cleanup ==="
rmdir "$CGROUP" 2>/dev/null || true
rm -rf "$ROOTFS"
echo "Container destroyed."
```

---

## Container Runtimes

```
                   kubectl / kubelet
                         │
                         ▼
                  ┌──────────────┐
                  │     CRI      │  Container Runtime Interface
                  │  (standard)  │
                  └──────┬───────┘
                         │
              ┌──────────┼──────────┐
              ▼          ▼          ▼
        containerd    CRI-O     Docker*
              │          │        (deprecated in K8s)
              ▼          ▼
           ┌────────────────┐
           │     OCI        │  Open Container Initiative
           │  Runtime Spec  │
           └───────┬────────┘
                   │
              ┌────┼────┐
              ▼         ▼
            runc      crun
        (reference)  (fast, C)
              │
              ▼
     Linux kernel syscalls:
     clone() — namespaces
     cgroup writes
     mount() — overlayfs
     pivot_root()
     seccomp — syscall filter
```

```bash
# See what runtime K8s is using
kubectl get nodes -o wide  # CONTAINER-RUNTIME column
# containerd://1.6.x

# Interact with containerd
sudo ctr containers list
sudo ctr images list

# Interact with lower-level runc
sudo runc list
```

---

## Container Images

### Image Layers

```bash
# Pull and inspect an image
docker pull nginx:latest
docker image inspect nginx:latest | jq '.[0].RootFS'
# Shows all layers (each is a tar of filesystem changes)

# See layer sizes
docker history nginx:latest

# Dockerfile → layers:
# FROM ubuntu:22.04          ← Layer 1: base OS (~77MB)
# RUN apt-get install nginx  ← Layer 2: nginx package (~20MB)
# COPY app/ /var/www/        ← Layer 3: your code (~5MB)
# CMD ["nginx", "-g", "daemon off;"]  ← No new layer (just metadata)
```

### Efficient Dockerfiles

```dockerfile
# BAD: Big image, many layers
FROM ubuntu:22.04
RUN apt-get update
RUN apt-get install -y python3 python3-pip
RUN pip install flask
COPY . /app
RUN apt-get clean    # Too late! Previous layers still have the data

# GOOD: Multi-stage build, minimal layers
FROM python:3.11-slim AS builder
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

FROM python:3.11-slim
WORKDIR /app
COPY --from=builder /usr/local/lib/python3.11/site-packages /usr/local/lib/python3.11/site-packages
COPY . .
USER 1000:1000
CMD ["python", "app.py"]

# BEST: Distroless (no shell, no package manager, minimal attack surface)
FROM gcr.io/distroless/python3-debian12
COPY --from=builder /app /app
CMD ["app.py"]
```

---

## Docker Deep Dive

```bash
# === Container Lifecycle ===
docker run -d --name web nginx          # Create + start
docker ps                                # List running
docker ps -a                             # List all (including stopped)
docker stop web                          # SIGTERM → SIGKILL
docker start web                         # Start stopped container
docker restart web                       # Stop + start
docker rm web                            # Remove (must be stopped)
docker rm -f web                         # Force remove (running)

# === Debugging ===
docker logs web                          # View logs (stdout/stderr)
docker logs -f web                       # Follow logs
docker exec -it web /bin/bash            # Shell into container
docker inspect web                       # Full container metadata
docker stats                             # Live resource usage
docker top web                           # Processes inside container

# === Resource Limits (cgroups!) ===
docker run -d --name limited \
    --memory=256m \                      # memory.max
    --cpus=0.5 \                         # cpu.max
    --pids-limit=100 \                   # pids.max
    nginx

# Verify cgroup limits
CONTAINER_PID=$(docker inspect --format '{{.State.Pid}}' limited)
cat /proc/$CONTAINER_PID/cgroup
# Find the cgroup path and check its limits

# === Network ===
docker network ls
docker network inspect bridge
docker run -d --name web -p 8080:80 nginx  # Port mapping (iptables DNAT!)
sudo iptables -t nat -L -n | grep 8080     # See the rule!

# === Volumes ===
docker volume create mydata
docker run -d -v mydata:/data nginx        # Named volume
docker run -d -v /host/path:/container/path nginx  # Bind mount
```

---

## Security: seccomp, AppArmor, Capabilities

### Linux Capabilities

Instead of all-or-nothing root, capabilities give fine-grained privileges:

```bash
# See capabilities of a process
cat /proc/$$/status | grep Cap
getpcaps $$

# Key capabilities
# CAP_NET_ADMIN    — Network configuration (iptables, routing)
# CAP_NET_BIND_SERVICE — Bind ports < 1024
# CAP_SYS_ADMIN    — Mount, namespaces, many admin ops
# CAP_SYS_PTRACE   — Debug other processes
# CAP_CHOWN        — Change file ownership
# CAP_DAC_OVERRIDE — Bypass file permission checks
# CAP_KILL         — Send signals to any process

# Docker drops many capabilities by default
docker run --cap-drop=ALL --cap-add=NET_BIND_SERVICE nginx
```

### seccomp — System Call Filter

```bash
# seccomp limits which syscalls a process can make
# Check if seccomp is enabled
grep Seccomp /proc/$$/status
# Seccomp: 0 (disabled), 1 (strict), 2 (filter)

# Docker default seccomp profile blocks ~44 of 300+ syscalls
docker run --security-opt seccomp=unconfined nginx  # Disable (dangerous!)
```

### K8s Security Context

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: secure-pod
spec:
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    runAsGroup: 3000
    seccompProfile:
      type: RuntimeDefault       # Use default seccomp
  containers:
  - name: app
    image: myapp
    securityContext:
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true    # No writes to container FS
      capabilities:
        drop: ["ALL"]                  # Drop ALL capabilities
        add: ["NET_BIND_SERVICE"]      # Add only what's needed
```

---

## K8s Connection

| Linux Internal | K8s Concept | Relationship |
|----------------|-------------|--------------|
| PID namespace | Container isolation | Each container has its own PID space |
| Network namespace | Pod networking | All containers in a pod share one |
| Mount namespace | Container filesystem | Each container has its own mounts |
| UTS namespace | Pod hostname | `spec.hostname` in Pod spec |
| cgroups | Resource limits/requests | `resources:` in container spec |
| OverlayFS | Container image layers | Image pull + container layer |
| seccomp | SecurityContext | `seccompProfile` in Pod spec |
| Capabilities | SecurityContext | `capabilities:` drop/add |
| pivot_root | Container rootfs | Container runtime changes root |
| clone() | Container creation | CRI creates containers via clone |

### How K8s Creates a Pod (Under the Hood)

```
kubectl apply -f pod.yaml
         │
         ▼
  API Server → etcd (store desired state)
         │
         ▼
  Scheduler → picks a node
         │
         ▼
  Kubelet on the node receives the pod spec
         │
         ▼
  Kubelet calls CRI (Container Runtime Interface)
         │
         ▼
  containerd (or CRI-O)
         │
         ▼
  OCI runtime (runc):
    1. clone(CLONE_NEWPID | CLONE_NEWNET | CLONE_NEWNS | ...)
       → Creates new namespaces
    2. Set up cgroups (memory.max, cpu.max)
       → Resource limits from pod spec
    3. Mount overlayfs (image layers + writable layer)
       → Container filesystem
    4. Configure network namespace
       → CNI plugin creates veth + bridge + routes
    5. Apply seccomp profile
       → Syscall filtering
    6. pivot_root to container rootfs
       → Process now sees only container filesystem
    7. exec() the container entrypoint
       → Your application starts as PID 1
```

---

**Previous**: [← Part 5 - Shell Scripting](05-shell-scripting.md) | **Next**: [Part 7 - Linux-to-Kubernetes Mapping →](07-linux-to-k8s.md)
