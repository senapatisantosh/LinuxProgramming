# Part 1: Linux Fundamentals

## Table of Contents
- [What Is Linux, Really?](#what-is-linux-really)
- [The Kernel](#the-kernel)
- [User Space vs Kernel Space](#user-space-vs-kernel-space)
- [The Boot Process](#the-boot-process)
- [The Shell](#the-shell)
- [Linux Distributions](#linux-distributions)
- [Essential Navigation](#essential-navigation)
- [Getting Help](#getting-help)
- [K8s Connection](#k8s-connection)

---

## What Is Linux, Really?

Linux is **not** an operating system. Linux is a **kernel** — the core program that manages hardware, memory, processes, and I/O. What people call "Linux" is actually GNU/Linux: the Linux kernel + GNU userland tools + a package manager + a desktop/server environment.

```
┌──────────────────────────────────────────────┐
│              User Applications               │
│         (bash, nginx, python, kubectl)       │
├──────────────────────────────────────────────┤
│              System Libraries                │
│           (glibc, libssl, libcurl)           │
├──────────────────────────────────────────────┤
│              System Calls (syscalls)         │
│     (open, read, write, fork, exec, mmap)   │
├──────────────────────────────────────────────┤
│              LINUX KERNEL                    │
│  ┌──────────┬──────────┬──────────────────┐  │
│  │ Process  │ Memory   │ Filesystem       │  │
│  │ Scheduler│ Manager  │ (VFS, ext4, xfs) │  │
│  ├──────────┼──────────┼──────────────────┤  │
│  │ Network  │ Device   │ Security         │  │
│  │ Stack    │ Drivers  │ (SELinux,seccomp)│  │
│  └──────────┴──────────┴──────────────────┘  │
├──────────────────────────────────────────────┤
│              Hardware (CPU, RAM, Disk, NIC)  │
└──────────────────────────────────────────────┘
```

### Why This Matters for K8s
Every Kubernetes node runs a Linux kernel. The kubelet, container runtime, and kube-proxy all make **syscalls** to the kernel. Understanding this stack means you can debug K8s at any layer.

---

## The Kernel

### Check Your Kernel

```bash
# Kernel version
uname -r
# Output: 5.15.0-91-generic

# Full system info
uname -a

# Detailed kernel info
cat /proc/version

# Kernel parameters (live tuning)
sysctl -a | head -20

# Kernel modules loaded
lsmod

# Kernel ring buffer (boot messages, hardware detection)
dmesg | tail -20
```

### Kernel Modules

Kernel modules are loadable pieces of kernel code (device drivers, filesystem support, etc.)

```bash
# List loaded modules
lsmod

# Get info about a module
modinfo ext4

# Load a module
sudo modprobe br_netfilter    # Required for K8s networking!

# Remove a module
sudo modprobe -r modulename

# Make module load permanent across reboots
echo "br_netfilter" | sudo tee /etc/modules-load.d/k8s.conf
```

> **K8s Pro Tip**: Kubernetes requires `br_netfilter` and `overlay` kernel modules. If pods can't communicate, check `lsmod | grep br_netfilter` first.

### Sysctl — Runtime Kernel Tuning

```bash
# View a specific parameter
sysctl net.ipv4.ip_forward

# Enable IP forwarding (required for K8s)
sudo sysctl -w net.ipv4.ip_forward=1

# Make persistent
echo "net.ipv4.ip_forward = 1" | sudo tee /etc/sysctl.d/k8s.conf
sudo sysctl --system
```

**Critical K8s sysctls:**
```bash
# /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
```

---

## User Space vs Kernel Space

```
┌─────────────────────────────────────────┐
│           USER SPACE (Ring 3)           │
│                                         │
│  Your programs run here. They CANNOT    │
│  directly access hardware. They must    │
│  ask the kernel via system calls.       │
│                                         │
│  bash ──► write() ──────────┐           │
│  nginx ──► socket() ────────┤           │
│  kubelet ──► clone() ───────┤           │
│                             ▼           │
├─────────── SYSCALL BOUNDARY ────────────┤
│                             │           │
│           KERNEL SPACE (Ring 0)         │
│                                         │
│  Full hardware access. Manages:         │
│  - CPU scheduling                       │
│  - Memory allocation (virtual memory)   │
│  - Disk I/O                             │
│  - Network packets                      │
│  - Device drivers                       │
└─────────────────────────────────────────┘
```

### See Syscalls in Action

```bash
# Trace system calls of a command
strace ls /tmp 2>&1 | head -30

# Count syscalls by type
strace -c ls /tmp

# Trace a running process (by PID)
sudo strace -p $(pgrep nginx) -e trace=network

# Trace file-related syscalls
strace -e trace=file cat /etc/hostname
```

**Example output from `strace ls`:**
```
execve("/usr/bin/ls", ["ls", "/tmp"], ...) = 0   ← kernel runs the program
openat(AT_FDCWD, "/tmp", O_RDONLY)        = 3    ← kernel opens directory
getdents64(3, /* 5 entries */, 32768)     = 152  ← kernel reads dir entries
write(1, "file1  file2  file3\n", 20)     = 20   ← kernel writes to stdout
```

---

## The Boot Process

```
Power On
   │
   ▼
┌──────────┐    ┌──────────┐    ┌──────────┐    ┌──────────────┐
│  BIOS/   │───►│  Boot    │───►│  Kernel  │───►│  init/systemd│
│  UEFI    │    │  Loader  │    │  Init    │    │  (PID 1)     │
│          │    │ (GRUB2)  │    │          │    │              │
└──────────┘    └──────────┘    └──────────┘    └──────┬───────┘
                                                       │
                                                       ▼
                                              ┌──────────────────┐
                                              │  Services Start  │
                                              │  - networking    │
                                              │  - sshd          │
                                              │  - kubelet       │
                                              │  - containerd    │
                                              └──────────────────┘
```

### Step-by-Step

```bash
# 1. Check boot mode (BIOS vs UEFI)
[ -d /sys/firmware/efi ] && echo "UEFI" || echo "BIOS"

# 2. Check bootloader
cat /etc/default/grub

# 3. See kernel boot parameters
cat /proc/cmdline

# 4. Check init system (should be systemd on modern distros)
ps -p 1 -o comm=
# Output: systemd

# 5. See boot timeline
systemd-analyze

# 6. See what slowed down boot
systemd-analyze blame | head -10

# 7. See boot target (runlevel equivalent)
systemctl get-default
# multi-user.target  = server (no GUI)
# graphical.target   = desktop (with GUI)
```

> **K8s Connection**: K8s nodes must boot with `systemd` properly starting `kubelet` and `containerd`. If a node is `NotReady`, start debugging from `systemctl status kubelet`.

---

## The Shell

The shell is your interface to the kernel. It's a program that reads commands, interprets them, and asks the kernel to execute them.

### Common Shells

```bash
# See available shells
cat /etc/shells

# See your current shell
echo $SHELL

# See what shell you're actually running
echo $0
```

| Shell | Path | Notes |
|-------|------|-------|
| bash | /bin/bash | Default on most distros, scripting standard |
| zsh | /usr/bin/zsh | macOS default, richer interactive features |
| sh | /bin/sh | POSIX-compliant, minimal, used in scripts |
| dash | /usr/bin/dash | Ubuntu's /bin/sh, fastest for scripts |
| fish | /usr/bin/fish | User-friendly, NOT POSIX-compatible |

### Shell Basics

```bash
# Variables
MY_NAME="Linux Learner"
echo "Hello, $MY_NAME"

# Environment variables (visible to child processes)
export PATH="$PATH:/opt/mytools"
echo $PATH

# See all environment variables
env
printenv

# Key environment variables
echo $HOME       # Home directory
echo $USER       # Current user
echo $PWD        # Current directory
echo $SHELL      # Default shell
echo $?          # Exit code of last command (0 = success)
echo $$          # Current shell PID
echo $!          # PID of last background process

# Command history
history
history | grep "docker"

# Reverse search (press Ctrl+R, then type)
# Ctrl+R  → search backwards through history
# Ctrl+A  → move cursor to beginning of line
# Ctrl+E  → move cursor to end of line
# Ctrl+K  → kill (cut) text from cursor to end
# Ctrl+U  → kill text from cursor to beginning
# Ctrl+W  → kill previous word
# Ctrl+Y  → yank (paste) killed text
# Ctrl+L  → clear screen
# Ctrl+C  → cancel current command
# Ctrl+D  → exit shell / send EOF
# Ctrl+Z  → suspend current process (see Part 3)
```

### Command Types

```bash
# Check what a command is
type ls        # ls is aliased to 'ls --color=auto'
type cd        # cd is a shell builtin
type kubectl   # kubectl is /usr/local/bin/kubectl

# Which binary will run?
which python3
which kubectl

# Where is everything related to a command?
whereis bash
```

---

## Linux Distributions

```
                    Linux Kernel
                         │
          ┌──────────────┼──────────────┐
          ▼              ▼              ▼
       Debian         Red Hat        Independent
          │              │              │
    ┌─────┼─────┐   ┌───┼───┐     ┌───┼────┐
    ▼     ▼     ▼   ▼   ▼   ▼     ▼   ▼    ▼
  Ubuntu Kali  Mint RHEL CentOS  Arch Alpine Gentoo
                     │   Fedora        │
                  Amazon              Used in
                  Linux 2           containers!
```

| Distro | Package Manager | Use Case | K8s Relevance |
|--------|----------------|----------|---------------|
| Ubuntu | apt | General purpose, most tutorials | Common K8s node OS |
| RHEL/CentOS | yum/dnf | Enterprise servers | Enterprise K8s, OpenShift |
| Alpine | apk | Minimal (5MB base) | **Default for container images** |
| Amazon Linux | yum | AWS | EKS node default |
| Bottlerocket | N/A | Container-optimized | Purpose-built for K8s |

### Package Management Basics

```bash
# === Debian/Ubuntu (apt) ===
sudo apt update                  # Refresh package index
sudo apt upgrade                 # Upgrade all packages
sudo apt install nginx           # Install a package
sudo apt remove nginx            # Remove a package
sudo apt autoremove              # Remove unused dependencies
dpkg -l | grep nginx             # List installed packages
apt search keyword               # Search for packages
apt show nginx                   # Package details

# === RHEL/CentOS/Fedora (dnf/yum) ===
sudo dnf update
sudo dnf install nginx
sudo dnf remove nginx
rpm -qa | grep nginx

# === Alpine (apk) — Used in container images ===
apk update
apk add nginx
apk del nginx
apk search nginx
```

---

## Essential Navigation

```bash
# === Where Am I? ===
pwd                    # Print working directory
whoami                 # Current user
hostname               # Machine name
id                     # User ID, group IDs

# === Moving Around ===
cd /etc                # Go to absolute path
cd ~                   # Go to home directory
cd -                   # Go to previous directory
cd ..                  # Go up one level
cd ../..               # Go up two levels

# === Looking Around ===
ls                     # List files
ls -la                 # List all (including hidden), long format
ls -lah                # Human-readable sizes
ls -lt                 # Sort by modification time
ls -lS                 # Sort by size
ls -R                  # Recursive listing

# === Reading Files ===
cat file.txt           # Print entire file
less file.txt          # Paginated view (q to quit)
head -n 20 file.txt    # First 20 lines
tail -n 20 file.txt    # Last 20 lines
tail -f /var/log/syslog  # Follow file in real-time (great for logs!)
wc -l file.txt         # Count lines
file somefile          # Detect file type

# === Finding Things ===
find / -name "kubelet" -type f 2>/dev/null     # Find file by name
find /etc -name "*.conf" -mtime -7             # Modified in last 7 days
find /var/log -size +100M                       # Files larger than 100MB
locate filename        # Fast search (uses pre-built index)
which kubectl          # Find binary in PATH

# === Creating/Removing ===
mkdir -p /opt/myapp/config      # Create nested directories
touch newfile.txt               # Create empty file / update timestamp
cp -r source/ dest/             # Copy recursively
mv old.txt new.txt              # Move/rename
rm file.txt                     # Remove file
rm -rf directory/               # Remove directory (DANGEROUS!)
ln -s /path/to/target linkname  # Create symbolic link
```

---

## Getting Help

```bash
# Manual pages (comprehensive)
man ls
man 5 passwd            # Section 5 = file formats

# Brief help
ls --help
kubectl --help

# One-line description
whatis ls

# Search man pages by keyword
apropos "network"
man -k "file system"

# Info pages (GNU detailed docs)
info coreutils
```

### Man Page Sections

| Section | Contents | Example |
|---------|----------|---------|
| 1 | User commands | `man 1 ls` |
| 2 | System calls | `man 2 open` |
| 3 | Library functions | `man 3 printf` |
| 5 | File formats | `man 5 passwd` |
| 8 | Admin commands | `man 8 iptables` |

---

## K8s Connection

| Linux Concept | K8s Equivalent | Why It Matters |
|---------------|----------------|----------------|
| Kernel | Node's OS kernel | Container runtime talks to kernel |
| syscalls | Container sandboxing (seccomp) | Limit what containers can do |
| Kernel modules | K8s prerequisites | `br_netfilter`, `overlay` required |
| sysctl params | Node configuration | IP forwarding, bridge settings |
| systemd | kubelet service management | `systemctl status kubelet` |
| Boot process | Node startup sequence | Debug `NotReady` nodes |
| Package manager | Helm (K8s package manager) | Same concept, different layer |
| Shell | `kubectl exec -it pod -- /bin/sh` | Debugging inside containers |

---

## Hands-On Lab

Save and run the exploration script:

```bash
chmod +x docs/scripts/01-explore-system.sh
./docs/scripts/01-explore-system.sh
```

See [scripts/01-explore-system.sh](scripts/01-explore-system.sh) for the full lab.

---

**Next**: [Part 2 - File System & Permissions](02-filesystem-permissions.md) →
