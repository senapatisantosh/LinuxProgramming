# Part 2: File System & Permissions

## Table of Contents
- [Everything Is a File](#everything-is-a-file)
- [The Directory Hierarchy](#the-directory-hierarchy)
- [File Types](#file-types)
- [Inodes — The Real Identity](#inodes--the-real-identity)
- [Links: Hard vs Symbolic](#links-hard-vs-symbolic)
- [Permissions Deep Dive](#permissions-deep-dive)
- [Ownership](#ownership)
- [Special Permissions](#special-permissions)
- [Access Control Lists (ACLs)](#access-control-lists-acls)
- [Mount Points & Filesystems](#mount-points--filesystems)
- [Disk Management](#disk-management)
- [/proc and /sys — Virtual Filesystems](#proc-and-sys--virtual-filesystems)
- [K8s Connection](#k8s-connection)

---

## Everything Is a File

This is the single most important Linux concept. **Everything** is represented as a file:

```
Regular file      →  /etc/passwd
Directory         →  /home/user/   (a file that lists other files)
Device            →  /dev/sda      (your hard disk)
Process info      →  /proc/1/status (PID 1's status)
Network socket    →  /proc/net/tcp
Pipe              →  created by |
Symbolic link     →  /usr/bin/python → /usr/bin/python3.10
```

```bash
# Prove it: everything has a file descriptor
ls -la /proc/$$/fd    # File descriptors of current shell
# 0 → stdin, 1 → stdout, 2 → stderr

# See open files for any process
ls -la /proc/$(pgrep bash | head -1)/fd

# Count open files system-wide
cat /proc/sys/fs/file-nr
```

---

## The Directory Hierarchy

```
/                          ← Root of EVERYTHING
├── bin/                   ← Essential binaries (ls, cp, bash)
├── sbin/                  ← System binaries (iptables, fdisk)
├── etc/                   ← Configuration files (CRITICAL for debugging)
│   ├── passwd             ← User accounts
│   ├── shadow             ← Password hashes (root-only)
│   ├── group              ← Group definitions
│   ├── fstab              ← Filesystem mount table
│   ├── hosts              ← Static hostname resolution
│   ├── resolv.conf        ← DNS configuration
│   ├── ssh/               ← SSH server config
│   ├── systemd/           ← Systemd unit overrides
│   └── kubernetes/        ← K8s config (kubeconfig, manifests)
├── home/                  ← User home directories
│   └── user/
│       └── .kube/config   ← kubectl configuration!
├── var/                   ← Variable data
│   ├── log/               ← ALL THE LOGS
│   │   ├── syslog         ← System log
│   │   ├── auth.log       ← Auth/sudo log
│   │   └── containers/    ← Container logs!
│   ├── lib/               ← Persistent application data
│   │   ├── docker/        ← Docker data (images, containers)
│   │   └── kubelet/       ← Kubelet data
│   └── run/               ← Runtime data (PIDs, sockets)
│       ├── containerd/    ← containerd socket
│       └── docker.sock    ← Docker socket
├── proc/                  ← Virtual: process & kernel info (NOT on disk)
├── sys/                   ← Virtual: kernel objects (NOT on disk)
├── dev/                   ← Device files
│   ├── null               ← Black hole (discard output)
│   ├── zero               ← Infinite zeros
│   ├── random             ← Random bytes
│   └── sda                ← First disk
├── tmp/                   ← Temporary files (cleared on reboot)
├── opt/                   ← Optional/third-party software
│   └── cni/               ← K8s CNI plugins live here!
└── usr/                   ← User system resources
    ├── local/bin/         ← Locally installed binaries
    └── share/             ← Shared data
```

---

## File Types

```bash
# See file type with ls -l (first character)
ls -la /dev/ | head -20
```

| Symbol | Type | Example | Description |
|--------|------|---------|-------------|
| `-` | Regular file | `/etc/passwd` | Normal file |
| `d` | Directory | `/home/` | Contains other files |
| `l` | Symbolic link | `/usr/bin/python3` | Points to another file |
| `c` | Character device | `/dev/tty` | Stream devices (terminal, serial) |
| `b` | Block device | `/dev/sda` | Block devices (disks) |
| `p` | Named pipe (FIFO) | Created with `mkfifo` | Inter-process communication |
| `s` | Socket | `/var/run/docker.sock` | Network/IPC communication |

```bash
# Detect file type
file /etc/passwd          # ASCII text
file /bin/ls              # ELF 64-bit LSB executable
file /dev/sda             # block special
file /var/run/docker.sock # socket (if Docker is running)

# The stat command gives full details
stat /etc/passwd
```

> **K8s Connection**: `/var/run/containerd/containerd.sock` is a Unix **socket file**. The kubelet communicates with the container runtime through this socket using the CRI (Container Runtime Interface).

---

## Inodes — The Real Identity

A filename is just a label. The **inode** is the real file identity.

```
┌──────────────┐     ┌──────────────────────────────────┐
│  Directory    │     │  Inode Table                     │
│  Entry        │     │                                  │
│              │     │  Inode 12345:                    │
│  "config.yml" ──────►  - File type: regular           │
│              │     │  - Permissions: rw-r--r--        │
│              │     │  - Owner: root                   │
│              │     │  - Size: 2048 bytes              │
│              │     │  - Timestamps                    │
│              │     │  - Data block pointers ──────┐   │
│              │     │                              │   │
└──────────────┘     └──────────────────────────────┼───┘
                                                    │
                          ┌─────────────────────────┘
                          ▼
                     ┌──────────┐
                     │  Data    │
                     │  Blocks  │
                     │  (actual │
                     │  content)│
                     └──────────┘
```

```bash
# See inode number
ls -i /etc/passwd

# See inode details
stat /etc/passwd

# See inode usage on a filesystem
df -i

# If you run out of inodes, you can't create new files
# even if disk space is available! (common container issue)
```

---

## Links: Hard vs Symbolic

```bash
# Create a test file
echo "original content" > /tmp/original.txt

# HARD LINK: another directory entry pointing to the same inode
ln /tmp/original.txt /tmp/hardlink.txt
ls -li /tmp/original.txt /tmp/hardlink.txt
# Same inode number! Same data. Deleting one doesn't affect the other.

# SYMBOLIC (SOFT) LINK: a pointer to a filename
ln -s /tmp/original.txt /tmp/symlink.txt
ls -li /tmp/symlink.txt
# Different inode! Points to the name, not the data.
# If you delete original.txt, symlink becomes "dangling"

# Comparison
stat /tmp/original.txt   # Links: 2 (original + hardlink)
stat /tmp/symlink.txt    # Links: 1, Type: symbolic link
```

```
Hard Link:                    Symbolic Link:

  "original.txt" ─┐            "original.txt" → inode 100 → [data]
                   ├→ inode 100 → [data]            ↑
  "hardlink.txt" ──┘            "symlink.txt" → "original.txt"
                              (points to name, not inode)
```

---

## Permissions Deep Dive

### Reading Permission Strings

```
-rwxr-xr-- 1 root staff 4096 Jan 15 10:30 script.sh
│├──┤├──┤├──┤ │ │    │     │    │           │
│ │   │   │  │ │    │     │    │           └── filename
│ │   │   │  │ │    │     │    └── modification time
│ │   │   │  │ │    │     └── file size
│ │   │   │  │ │    └── group owner
│ │   │   │  │ └── user owner
│ │   │   │  └── hard link count
│ │   │   └── others: r-- (read only)
│ │   └── group: r-x (read + execute)
│ └── user/owner: rwx (read + write + execute)
└── file type: - (regular file)
```

### Permission Values

| Symbol | Octal | Binary | Meaning |
|--------|-------|--------|---------|
| `r` | 4 | 100 | Read |
| `w` | 2 | 010 | Write |
| `x` | 1 | 001 | Execute |
| `-` | 0 | 000 | No permission |

### Common Permission Patterns

| Octal | String | Use Case |
|-------|--------|----------|
| `755` | `rwxr-xr-x` | Executables, directories |
| `644` | `rw-r--r--` | Regular files |
| `600` | `rw-------` | Private files (SSH keys!) |
| `700` | `rwx------` | Private directories |
| `777` | `rwxrwxrwx` | **NEVER use this** (security risk) |
| `440` | `r--r-----` | Sensitive config files |

### chmod — Change Permissions

```bash
# Symbolic mode
chmod u+x script.sh        # Add execute for user
chmod g-w file.txt          # Remove write for group
chmod o=r file.txt          # Set others to read-only
chmod a+r file.txt          # Add read for all
chmod u+x,g+rx,o-rwx file  # Multiple changes

# Numeric mode (most common)
chmod 755 script.sh         # rwxr-xr-x
chmod 644 config.yml        # rw-r--r--
chmod 600 ~/.ssh/id_rsa     # rw------- (REQUIRED for SSH keys)

# Recursive (for directories)
chmod -R 755 /var/www/
```

### Directory Permissions (Tricky!)

For directories, permissions mean something different:

| Permission | On Files | On Directories |
|-----------|----------|----------------|
| `r` (read) | View contents | List files (`ls`) |
| `w` (write) | Modify contents | Create/delete files inside |
| `x` (execute) | Run as program | Enter directory (`cd`) |

```bash
# You need x on a directory to cd into it
mkdir /tmp/testdir
chmod 644 /tmp/testdir   # rw-r--r--
cd /tmp/testdir           # Permission denied! No x!
chmod 755 /tmp/testdir   # rwxr-xr-x
cd /tmp/testdir           # Works now
```

---

## Ownership

```bash
# Change owner
sudo chown user:group file.txt

# Change owner recursively
sudo chown -R www-data:www-data /var/www/

# Change only group
sudo chgrp docker /var/run/docker.sock

# See current user and groups
id
groups

# Add user to a group (e.g., docker group)
sudo usermod -aG docker $USER
# Must log out and back in for this to take effect!
```

### User Management

```bash
# Create a user
sudo useradd -m -s /bin/bash newuser    # -m creates home dir
sudo passwd newuser                      # Set password

# See user info
cat /etc/passwd | grep newuser
# newuser:x:1001:1001::/home/newuser:/bin/bash
# user:password:UID:GID:comment:home:shell

# See group info
cat /etc/group | grep docker

# Switch user
su - newuser           # Switch to newuser (- loads their env)
sudo -i                # Switch to root
sudo -u www-data bash  # Run bash as www-data
```

---

## Special Permissions

### SUID, SGID, Sticky Bit

```bash
# SUID (Set User ID) - Runs as the file OWNER, not the caller
# Example: /usr/bin/passwd runs as root even when you run it
ls -la /usr/bin/passwd
# -rwsr-xr-x 1 root root ... /usr/bin/passwd
#    ^ SUID bit (s instead of x)

chmod u+s executable    # Set SUID
chmod 4755 executable   # Numeric (4 = SUID prefix)

# SGID (Set Group ID) - On dirs: new files inherit group
chmod g+s /shared/      # New files get directory's group
chmod 2755 /shared/     # Numeric (2 = SGID prefix)

# Sticky Bit - On dirs: only owner can delete their files
# Example: /tmp has sticky bit
ls -ld /tmp
# drwxrwxrwt ... /tmp
#          ^ sticky bit (t)

chmod +t /shared/       # Set sticky bit
chmod 1777 /shared/     # Numeric (1 = sticky prefix)
```

---

## Access Control Lists (ACLs)

When basic permissions aren't enough:

```bash
# View ACLs
getfacl /shared/project

# Grant specific user read+write
setfacl -m u:john:rw /shared/project/file.txt

# Grant specific group read
setfacl -m g:devops:r /shared/project/

# Set default ACLs (inherited by new files in directory)
setfacl -d -m g:devops:rwx /shared/project/

# Remove ACL
setfacl -x u:john /shared/project/file.txt

# Remove all ACLs
setfacl -b /shared/project/file.txt
```

---

## Mount Points & Filesystems

### Understanding Mounts

```
┌─────────────────────────────────────────────┐
│                    / (root)                  │
│                                              │
│  /home ──────► mounted from /dev/sda2       │
│  /boot ──────► mounted from /dev/sda1       │
│  /tmp  ──────► tmpfs (RAM-based!)           │
│  /proc ──────► procfs (virtual, kernel)     │
│  /sys  ──────► sysfs (virtual, kernel)      │
│  /mnt/data ──► mounted from /dev/sdb1       │
│  /mnt/nfs ───► NFS mount from server:/share │
│                                              │
└─────────────────────────────────────────────┘
```

```bash
# See all mounted filesystems
mount | column -t
df -hT                    # Disk free with filesystem type

# See /etc/fstab (filesystem table — mounts at boot)
cat /etc/fstab

# Mount a filesystem
sudo mount /dev/sdb1 /mnt/data
sudo mount -t nfs server:/share /mnt/nfs

# Unmount
sudo umount /mnt/data

# Mount a tmpfs (RAM disk — fast temp storage)
sudo mount -t tmpfs -o size=512m tmpfs /mnt/ramdisk

# Bind mount (mount a directory to another location)
sudo mount --bind /var/log /mnt/logs
```

### Common Filesystem Types

| Type | Description | K8s Relevance |
|------|-------------|---------------|
| ext4 | Default Linux filesystem | Node filesystem |
| xfs | High-performance, RHEL default | Common on K8s nodes |
| tmpfs | RAM-based (volatile) | `emptyDir` with `medium: Memory` |
| overlayfs | Layered filesystem | **Container image layers!** |
| nfs | Network filesystem | K8s NFS PersistentVolumes |
| ceph | Distributed storage | Rook-Ceph in K8s |

---

## Disk Management

```bash
# List block devices
lsblk

# Disk usage by directory
du -sh /var/log/*        # Size of each item in /var/log
du -sh /home/*           # Size of each home directory

# Find large files
find / -type f -size +100M -exec ls -lh {} \; 2>/dev/null

# Disk I/O stats
iostat -x 1 5            # Extended stats, every 1s, 5 times

# Partition a disk (be careful!)
sudo fdisk -l             # List all disks and partitions
# sudo fdisk /dev/sdb     # Interactive partitioning (CAREFUL!)

# Create a filesystem
# sudo mkfs.ext4 /dev/sdb1

# Check/repair filesystem
# sudo fsck /dev/sdb1     # Only on unmounted filesystems!
```

---

## /proc and /sys — Virtual Filesystems

These directories don't exist on disk. The kernel generates their contents on-the-fly.

### /proc — Process & System Info

```bash
# Per-process info
ls /proc/1/               # PID 1 (systemd) info
cat /proc/1/status         # Process status
cat /proc/1/cmdline        # Command that started it
cat /proc/1/environ        # Environment variables
ls -la /proc/1/fd/         # Open file descriptors
cat /proc/1/limits         # Resource limits

# System-wide info
cat /proc/cpuinfo          # CPU details
cat /proc/meminfo          # Memory details
cat /proc/loadavg          # Load average
cat /proc/uptime           # System uptime
cat /proc/filesystems      # Supported filesystems
cat /proc/mounts           # Current mounts

# Network info
cat /proc/net/tcp          # Open TCP connections
cat /proc/net/udp          # Open UDP connections
cat /proc/net/dev          # Network interface stats

# Tunable kernel parameters
cat /proc/sys/net/ipv4/ip_forward
cat /proc/sys/fs/file-max
cat /proc/sys/vm/swappiness
```

### /sys — Kernel Objects

```bash
# Hardware info
ls /sys/class/net/                     # Network interfaces
cat /sys/class/net/eth0/address        # MAC address
cat /sys/class/net/eth0/speed          # Link speed

# Block device info
ls /sys/block/
cat /sys/block/sda/size

# CPU info
ls /sys/devices/system/cpu/
```

> **K8s Pro Tip**: When debugging container resource issues, check `/proc/<pid>/cgroup` to see which cgroup a process belongs to. This is how K8s enforces resource limits.

---

## K8s Connection

| Linux Concept | K8s Equivalent | Example |
|---------------|----------------|---------|
| File permissions (chmod) | `SecurityContext` in Pod spec | `runAsUser: 1000`, `fsGroup: 2000` |
| Mount points | Volume mounts in containers | `volumeMounts` in Pod spec |
| ext4/xfs | StorageClass filesystem | `fsType: ext4` |
| tmpfs | `emptyDir` with `medium: Memory` | In-memory volumes |
| NFS mounts | NFS PersistentVolume | Shared storage across pods |
| overlayfs | Container image layers | Each Docker layer is an overlay |
| `/proc` | Container isolation | Each container gets its own `/proc` view |
| Disk usage (`df`, `du`) | Resource monitoring | Node disk pressure eviction |
| Inodes | Container inode limits | `imagefs.inodesFree` eviction |
| Bind mounts | `hostPath` volumes | Mount host dir into container |

### K8s SecurityContext Example

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: security-demo
spec:
  securityContext:
    runAsUser: 1000       # Linux UID
    runAsGroup: 3000      # Linux GID
    fsGroup: 2000         # Group for mounted volumes
  containers:
  - name: app
    image: busybox
    command: ["sh", "-c", "id && ls -la /data"]
    securityContext:
      allowPrivilegeEscalation: false  # No SUID
      readOnlyRootFilesystem: true     # Immutable container
      capabilities:
        drop: ["ALL"]                   # Drop all Linux capabilities
    volumeMounts:
    - name: data
      mountPath: /data
  volumes:
  - name: data
    emptyDir: {}
```

### K8s PersistentVolume Example

```yaml
# This is the K8s equivalent of /etc/fstab + mount
apiVersion: v1
kind: PersistentVolume
metadata:
  name: nfs-pv
spec:
  capacity:
    storage: 10Gi
  accessModes:
    - ReadWriteMany           # Like NFS mount options
  nfs:
    server: 192.168.1.100     # NFS server
    path: /exports/data       # NFS export path
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: nfs-pvc
spec:
  accessModes:
    - ReadWriteMany
  resources:
    requests:
      storage: 10Gi
```

---

## Hands-On Lab

```bash
chmod +x docs/scripts/02-filesystem-lab.sh
./docs/scripts/02-filesystem-lab.sh
```

See [scripts/02-filesystem-lab.sh](scripts/02-filesystem-lab.sh)

---

**Previous**: [← Part 1 - Linux Fundamentals](01-linux-fundamentals.md) | **Next**: [Part 3 - Process Management →](03-process-management.md)
