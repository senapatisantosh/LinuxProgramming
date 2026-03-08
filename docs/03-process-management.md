# Part 3: Process Management

## Table of Contents
- [What Is a Process?](#what-is-a-process)
- [Process Creation: fork() and exec()](#process-creation-fork-and-exec)
- [Process States](#process-states)
- [Viewing Processes](#viewing-processes)
- [Signals](#signals)
- [Job Control](#job-control)
- [Process Priority & Nice Values](#process-priority--nice-values)
- [Resource Limits (ulimit)](#resource-limits-ulimit)
- [cgroups — The Foundation of Containers](#cgroups--the-foundation-of-containers)
- [systemd — The Service Manager](#systemd--the-service-manager)
- [K8s Connection](#k8s-connection)

---

## What Is a Process?

A process is a **running instance of a program**. Every command you run creates a process.

```
┌────────────────────────────────────────┐
│              Process                   │
│                                        │
│  PID: 1234                             │
│  PPID: 1 (parent PID)                 │
│  UID: 1000 (who owns it)              │
│  State: Running/Sleeping/Zombie...     │
│                                        │
│  ┌──────────┐  ┌──────────────────┐   │
│  │  Code    │  │  Memory          │   │
│  │ (text)   │  │  - Stack         │   │
│  │          │  │  - Heap          │   │
│  │          │  │  - Data segment  │   │
│  └──────────┘  └──────────────────┘   │
│                                        │
│  ┌──────────────────────────────────┐  │
│  │  File Descriptors               │  │
│  │  0: stdin  1: stdout  2: stderr │  │
│  │  3: /var/log/app.log            │  │
│  └──────────────────────────────────┘  │
│                                        │
│  ┌──────────────────────────────────┐  │
│  │  Environment Variables          │  │
│  │  PATH, HOME, USER, ...          │  │
│  └──────────────────────────────────┘  │
└────────────────────────────────────────┘
```

```bash
# Every process has a PID
echo $$        # Current shell's PID

# PID 1 is always the init system
ps -p 1

# See parent-child relationship
ps -ef --forest | head -30

# Count total processes
ps aux | wc -l
```

---

## Process Creation: fork() and exec()

This is how EVERY process in Linux is created:

```
1. Parent calls fork()     →  Creates exact copy of itself
2. Child calls exec()      →  Replaces itself with new program

Example: You type "ls" in bash:

  bash (PID 100)
       │
       │ fork()
       ▼
  bash (PID 101)    ← Child: exact copy of bash
       │
       │ exec("/bin/ls")
       ▼
  ls   (PID 101)    ← Replaced with ls program
       │
       │ exits
       ▼
  bash (PID 100)    ← Parent gets notified, continues
```

```bash
# Watch fork/exec in action with strace
strace -f -e trace=clone,execve bash -c "ls /tmp" 2>&1 | head -20
# clone() = new PID     ← fork happened
# execve("/bin/ls", ...) ← exec happened

# See process tree
pstree -p | head -30
# systemd(1)─┬─sshd(500)───sshd(1234)───bash(1235)───pstree(1240)
#             ├─kubelet(600)─┬─containerd(601)
#             │              └─...
```

> **K8s Connection**: When K8s creates a container, the container runtime uses `clone()` (a variant of fork with namespace flags) to create an isolated process. The container's PID 1 is the entrypoint process.

---

## Process States

```
                    ┌──────────┐
         fork()     │          │  schedule
        ────────►   │  READY   │◄─────────
                    │  (R)     │          │
                    └────┬─────┘          │
                         │                │
                    schedule              preempt
                         │                │
                         ▼                │
                    ┌──────────┐          │
                    │ RUNNING  ├──────────┘
                    │  (R)     │
                    └──┬───┬───┘
                       │   │
              wait for │   │ exit
              I/O      │   │
                       ▼   ▼
                ┌──────────┐  ┌──────────┐
                │ SLEEPING │  │  ZOMBIE  │
                │  (S/D)   │  │  (Z)     │
                └──────────┘  └──────────┘
```

| State | Symbol | Meaning |
|-------|--------|---------|
| Running | R | Currently executing on CPU |
| Sleeping (interruptible) | S | Waiting for event (most common) |
| Sleeping (uninterruptible) | D | Waiting for I/O (can't be killed!) |
| Stopped | T | Suspended (Ctrl+Z) |
| Zombie | Z | Finished but parent hasn't collected exit code |

```bash
# See process states
ps aux | awk '{print $8}' | sort | uniq -c | sort -rn
# Shows count of processes in each state

# Find zombie processes
ps aux | awk '$8=="Z"'

# Find uninterruptible sleep (D state — often I/O issues)
ps aux | awk '$8=="D"'
```

> **K8s Pro Tip**: A pod stuck in `Terminating` often has a process in **D state** (uninterruptible sleep) that can't receive SIGKILL. Check with `ps aux` inside the node.

---

## Viewing Processes

### ps — Process Snapshot

```bash
# BSD-style (most common)
ps aux                     # All processes, all users
ps aux | grep nginx        # Find specific process
ps aux --sort=-%mem | head # Top memory consumers
ps aux --sort=-%cpu | head # Top CPU consumers

# Unix-style
ps -ef                     # Full format
ps -ef --forest            # Show process tree

# Custom columns
ps -eo pid,ppid,user,%cpu,%mem,stat,start,time,comm | head
ps -eo pid,ppid,ni,pri,comm --sort=-ni | head  # By nice value

# Process for specific user
ps -u root
ps -u www-data
```

### top / htop — Real-Time Monitoring

```bash
# top — built-in process monitor
top
# Key bindings inside top:
#   P → Sort by CPU
#   M → Sort by Memory
#   k → Kill a process (enter PID)
#   1 → Show individual CPUs
#   q → Quit

# htop — better interactive monitor
htop    # (install: apt install htop)
# F5 → Tree view
# F6 → Sort by column
# F9 → Send signal
```

### /proc — Direct Process Inspection

```bash
PID=1  # Change to any PID

# Process status
cat /proc/$PID/status

# Command line
cat /proc/$PID/cmdline | tr '\0' ' '; echo

# Environment variables
cat /proc/$PID/environ | tr '\0' '\n' 2>/dev/null

# Memory map
cat /proc/$PID/maps | head

# Open files
ls -la /proc/$PID/fd/

# cgroup membership (KEY for K8s!)
cat /proc/$PID/cgroup

# Namespace info
ls -la /proc/$PID/ns/

# Resource limits
cat /proc/$PID/limits

# I/O stats
cat /proc/$PID/io 2>/dev/null
```

---

## Signals

Signals are how the kernel and processes communicate. They're the foundation of process lifecycle management.

### Signal Reference

| Signal | Number | Default Action | Use |
|--------|--------|----------------|-----|
| SIGHUP | 1 | Terminate | Reload config (daemon convention) |
| SIGINT | 2 | Terminate | Ctrl+C |
| SIGQUIT | 3 | Core dump | Ctrl+\ |
| SIGKILL | 9 | **Terminate (unblockable)** | Force kill |
| SIGTERM | 15 | Terminate | Graceful shutdown (default) |
| SIGSTOP | 19 | Stop (unblockable) | Pause process |
| SIGCONT | 18 | Continue | Resume paused process |
| SIGUSR1 | 10 | User-defined | App-specific (e.g., log rotation) |
| SIGUSR2 | 12 | User-defined | App-specific |
| SIGCHLD | 17 | Ignore | Child process died |

### Sending Signals

```bash
# Kill by PID
kill 1234          # Sends SIGTERM (15) — graceful
kill -9 1234       # Sends SIGKILL (9) — force (last resort!)
kill -HUP 1234     # Sends SIGHUP — reload config

# Kill by name
killall nginx      # Kill all processes named "nginx"
pkill -f "python app.py"  # Kill by full command match

# Kill by pattern
pgrep -f "worker"         # Find PIDs matching pattern
pkill -SIGUSR1 -f "gunicorn"  # Send custom signal

# Send signal to process group
kill -TERM -1234   # Negative PID = process group
```

### Graceful Shutdown Pattern

```
K8s sends SIGTERM to container PID 1
           │
           ▼
  ┌─────────────────────────┐
  │  Application catches    │
  │  SIGTERM:               │
  │  1. Stop accepting new  │
  │     connections         │
  │  2. Finish in-flight    │
  │     requests            │
  │  3. Close DB connections│
  │  4. Exit cleanly        │
  └─────────────────────────┘
           │
           │  If not dead after
           │  terminationGracePeriod
           │  (default 30s)
           ▼
  K8s sends SIGKILL (force kill)
```

> **K8s Pro Tip**: If your pod takes too long to stop, set `terminationGracePeriodSeconds` in the Pod spec. Your app MUST handle SIGTERM!

---

## Job Control

```bash
# Run in background
sleep 100 &
echo "Background PID: $!"

# See background jobs
jobs
jobs -l        # With PIDs

# Suspend foreground process
# Press Ctrl+Z
# [1]+  Stopped     sleep 100

# Resume in background
bg %1

# Bring back to foreground
fg %1

# Disown a job (survives terminal close)
sleep 1000 &
disown %1

# Run a command immune to hangups
nohup long-running-command &
# Output goes to nohup.out
```

---

## Process Priority & Nice Values

```
Nice value range: -20 (highest priority) to +19 (lowest priority)
Default: 0

     -20 ←──── Higher Priority ────── 0 ────── Lower Priority ────→ +19
      │                                │                              │
  Critical                          Normal                      Background
  system tasks                      processes                    batch jobs
```

```bash
# Start process with specific nice value
nice -n 10 ./backup-script.sh    # Lower priority
nice -n -5 ./critical-service    # Higher priority (needs root)

# Change running process priority
renice +15 -p 1234               # Lower priority of PID 1234
sudo renice -10 -p 1234          # Raise priority (needs root)

# See nice values
ps -eo pid,ni,comm --sort=-ni | head
```

---

## Resource Limits (ulimit)

```bash
# See all limits for current shell
ulimit -a

# Key limits
ulimit -n          # Max open files (default often 1024)
ulimit -u          # Max user processes
ulimit -v          # Max virtual memory

# Set limits (for current shell session)
ulimit -n 65536    # Increase open files

# Persistent limits: /etc/security/limits.conf
# username  type  resource  value
# *         soft  nofile    65536
# *         hard  nofile    65536
# root      soft  nproc     unlimited

# See limits for a running process
cat /proc/$(pgrep nginx | head -1)/limits 2>/dev/null
```

> **K8s Connection**: Container resource limits in K8s (CPU/memory) use **cgroups**, not ulimit. But ulimit still affects things like max open files inside containers.

---

## cgroups — The Foundation of Containers

Control Groups (cgroups) let you **limit, account for, and isolate** resource usage of process groups.

```
cgroup hierarchy (v2):

/sys/fs/cgroup/
├── cpu.max                    ← CPU limit for root group
├── memory.max                 ← Memory limit for root group
├── system.slice/              ← System services
│   ├── ssh.service/
│   └── nginx.service/
├── user.slice/                ← User sessions
│   └── user-1000.slice/
└── kubepods.slice/            ← K8s pods! ★
    ├── burstable/
    │   └── pod-abc123/
    │       ├── container-xyz/
    │       │   ├── cpu.max         ← Container CPU limit
    │       │   ├── memory.max      ← Container memory limit
    │       │   ├── memory.current  ← Current memory usage
    │       │   └── pids.max        ← Max processes
    │       └── ...
    └── guaranteed/
        └── pod-def456/
```

```bash
# See cgroup v2 hierarchy
ls /sys/fs/cgroup/

# See which cgroup a process belongs to
cat /proc/$$/cgroup

# See cgroup resource usage
cat /sys/fs/cgroup/memory.current 2>/dev/null
cat /sys/fs/cgroup/cpu.stat 2>/dev/null

# Create a cgroup (manual example)
sudo mkdir /sys/fs/cgroup/my-test-group

# Set memory limit (100MB)
echo "104857600" | sudo tee /sys/fs/cgroup/my-test-group/memory.max

# Set CPU limit (50% of one core)
echo "50000 100000" | sudo tee /sys/fs/cgroup/my-test-group/cpu.max
# Format: $MAX $PERIOD (50000/100000 = 50%)

# Add a process to the cgroup
echo $$ | sudo tee /sys/fs/cgroup/my-test-group/cgroup.procs

# See processes in a cgroup
cat /sys/fs/cgroup/my-test-group/cgroup.procs
```

### cgroup Resources You Can Control

| Resource | cgroup File | K8s Spec |
|----------|------------|----------|
| CPU limit | `cpu.max` | `resources.limits.cpu` |
| CPU request | `cpu.weight` | `resources.requests.cpu` |
| Memory limit | `memory.max` | `resources.limits.memory` |
| Memory request | `memory.min` | `resources.requests.memory` |
| Max PIDs | `pids.max` | PID limits per pod |
| I/O bandwidth | `io.max` | Not directly exposed |

> **K8s Pro Tip**: When a container is OOMKilled, it's the kernel's cgroup OOM killer in action. Check `dmesg | grep -i oom` on the node.

---

## systemd — The Service Manager

systemd is PID 1 on modern Linux. It manages services, mounts, timers, and more.

### Service Management

```bash
# === Status ===
systemctl status nginx            # Detailed status
systemctl is-active nginx         # Just active/inactive
systemctl is-enabled nginx        # Will it start at boot?

# === Start/Stop ===
sudo systemctl start nginx
sudo systemctl stop nginx
sudo systemctl restart nginx
sudo systemctl reload nginx       # Reload config without restart

# === Enable/Disable at boot ===
sudo systemctl enable nginx       # Start at boot
sudo systemctl disable nginx      # Don't start at boot
sudo systemctl enable --now nginx # Enable AND start immediately

# === List services ===
systemctl list-units --type=service
systemctl list-units --type=service --state=running
systemctl list-units --type=service --state=failed

# === View service logs ===
journalctl -u nginx              # All logs for nginx
journalctl -u nginx --since today
journalctl -u nginx -f           # Follow logs (like tail -f)
journalctl -u kubelet -n 50      # Last 50 lines
journalctl -p err                # Only error-level messages
journalctl --disk-usage          # Journal disk usage
```

### Unit Files

```bash
# See where the unit file is
systemctl show nginx -p FragmentPath

# View unit file
systemctl cat nginx

# Edit unit file (creates override)
sudo systemctl edit nginx
# Creates /etc/systemd/system/nginx.service.d/override.conf

# After editing unit files
sudo systemctl daemon-reload
```

### Example: Custom Service

```ini
# /etc/systemd/system/myapp.service
[Unit]
Description=My Application
After=network.target
Wants=network-online.target

[Service]
Type=simple
User=appuser
Group=appgroup
WorkingDirectory=/opt/myapp
ExecStart=/opt/myapp/bin/server --port 8080
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=5
LimitNOFILE=65536

# Security hardening
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

```bash
# Install and start
sudo systemctl daemon-reload
sudo systemctl enable --now myapp
systemctl status myapp
```

### systemd Timers (Modern cron)

```ini
# /etc/systemd/system/backup.timer
[Unit]
Description=Run backup daily

[Timer]
OnCalendar=daily
Persistent=true

[Install]
WantedBy=timers.target
```

```bash
# List active timers
systemctl list-timers --all
```

---

## K8s Connection

| Linux Concept | K8s Equivalent | Details |
|---------------|----------------|---------|
| Process (PID) | Container's PID 1 | Container entrypoint |
| fork()/exec() | Container creation | `clone()` with namespace flags |
| SIGTERM | Pod termination | `preStop` hook, then SIGTERM |
| SIGKILL | Force pod deletion | After `terminationGracePeriodSeconds` |
| Process tree | Pod's process tree | Multiple containers share network NS |
| cgroups | Resource limits/requests | `resources:` in Pod spec |
| OOM Killer | OOMKilled status | cgroup memory limit exceeded |
| systemd | kubelet service | `systemctl status kubelet` |
| systemd timer | CronJob | Scheduled workloads |
| ulimit | Container limits | Inherited or overridden |
| /proc/PID/cgroup | Pod resource accounting | Debug resource issues |
| nice/priority | PriorityClass | Pod scheduling priority |
| Zombie processes | Container PID 1 problem | Use `tini` or `dumb-init` |

### K8s Resource Limits Example

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: resource-demo
spec:
  containers:
  - name: app
    image: nginx
    resources:
      requests:        # Minimum guaranteed (cgroup cpu.weight)
        cpu: "250m"    # 250 millicores = 0.25 CPU
        memory: "128Mi"
      limits:          # Maximum allowed (cgroup cpu.max, memory.max)
        cpu: "500m"    # 500 millicores = 0.5 CPU
        memory: "256Mi" # OOMKilled if exceeded
```

**How it maps to cgroups:**
```bash
# On the K8s node, find the container's cgroup:
# /sys/fs/cgroup/kubepods.slice/kubepods-burstable.slice/kubepods-burstable-pod<UID>/

# CPU limit: 500m = 50000/100000
cat cpu.max  # 50000 100000

# Memory limit: 256Mi = 268435456 bytes
cat memory.max  # 268435456
```

---

**Previous**: [← Part 2 - File System & Permissions](02-filesystem-permissions.md) | **Next**: [Part 4 - Networking from Scratch →](04-networking.md)
