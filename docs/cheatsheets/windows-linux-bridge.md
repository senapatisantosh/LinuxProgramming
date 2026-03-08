# Windows-to-Linux Bridge Guide

> For staff engineers who work across both operating systems.

## Setting Up Linux on Windows

### WSL2 (Recommended)

```powershell
# PowerShell (Admin):
wsl --install -d Ubuntu-22.04
wsl --set-default-version 2

# After install:
wsl                          # Enter Linux
wsl -d Ubuntu-22.04          # Specific distro
wsl --list --verbose         # List installed distros
wsl --shutdown               # Shutdown all
wsl --export Ubuntu backup.tar  # Backup
wsl --import MyLinux C:\WSL\MyLinux backup.tar  # Restore
```

### WSL2 Tips

```bash
# Access Windows files from Linux:
ls /mnt/c/Users/YourName/

# Access Linux files from Windows:
# File Explorer → \\wsl$\Ubuntu-22.04\home\username\

# Run Windows executables from Linux:
explorer.exe .               # Open current dir in Explorer
code .                       # Open in VS Code
notepad.exe file.txt         # Open in Notepad
clip.exe < file.txt          # Copy to Windows clipboard

# Run Linux commands from PowerShell:
wsl ls -la
wsl grep "error" /var/log/syslog
```

### VS Code Integration

```bash
# In WSL, install VS Code server:
code .
# This opens VS Code on Windows connected to WSL Linux
# Terminal in VS Code = Linux bash
# File system = Linux filesystem
# Extensions run in Linux
```

---

## Command Mapping: Windows → Linux

### Navigation

| Windows (CMD/PowerShell) | Linux (Bash) | Notes |
|--------------------------|-------------|-------|
| `dir` | `ls -la` | List files |
| `cd` | `pwd` | Print current directory |
| `cd folder` | `cd folder` | Same! |
| `cd ..` | `cd ..` | Same! |
| `cd %USERPROFILE%` | `cd ~` | Home directory |
| `tree` | `tree` (or `find . -type d`) | Directory tree |
| `cls` | `clear` (or Ctrl+L) | Clear screen |

### File Operations

| Windows | Linux | Notes |
|---------|-------|-------|
| `copy file1 file2` | `cp file1 file2` | Copy file |
| `xcopy /E src dst` | `cp -r src dst` | Copy directory |
| `move file1 file2` | `mv file1 file2` | Move/rename |
| `del file` | `rm file` | Delete file |
| `rmdir /S folder` | `rm -rf folder` | Delete directory |
| `mkdir folder` | `mkdir -p folder` | Create directory |
| `type file` | `cat file` | Print file |
| `more file` | `less file` | Paginated view |
| `echo text > file` | `echo text > file` | Same! |
| `find "text" file` | `grep "text" file` | Search in file |
| `findstr /R "regex"` | `grep -E "regex"` | Regex search |
| `where program` | `which program` | Find binary |
| `mklink /D link target` | `ln -s target link` | Symbolic link |

### System Info

| Windows | Linux | Notes |
|---------|-------|-------|
| `systeminfo` | `uname -a` + `lsb_release -a` | System info |
| `hostname` | `hostname` | Same! |
| `whoami` | `whoami` | Same! |
| `tasklist` | `ps aux` | List processes |
| `taskkill /PID 1234` | `kill 1234` | Kill process |
| `taskmgr` | `top` / `htop` | Process monitor |
| `set` | `env` | Environment variables |
| `echo %PATH%` | `echo $PATH` | Path variable |

### Networking

| Windows | Linux | Notes |
|---------|-------|-------|
| `ipconfig` | `ip addr show` | Network config |
| `ipconfig /all` | `ip addr show` + `cat /etc/resolv.conf` | Full config |
| `ipconfig /flushdns` | `systemd-resolve --flush-caches` | Flush DNS |
| `ping host` | `ping -c 4 host` | Ping (Linux needs -c) |
| `tracert host` | `traceroute host` | Trace route |
| `netstat -an` | `ss -tunapl` | Connections |
| `netstat -b` | `ss -tlnp` | Listening ports |
| `nslookup domain` | `dig domain` / `nslookup domain` | DNS lookup |
| `route print` | `ip route show` | Routing table |
| `arp -a` | `ip neigh show` | ARP table |
| `netsh firewall` | `iptables -L` | Firewall |

### Services

| Windows | Linux | Notes |
|---------|-------|-------|
| `sc query` | `systemctl list-units` | List services |
| `sc start svc` | `systemctl start svc` | Start service |
| `sc stop svc` | `systemctl stop svc` | Stop service |
| `sc query svc` | `systemctl status svc` | Service status |
| `services.msc` | `systemctl` | Service manager |
| Task Scheduler | `crontab -e` | Scheduled tasks |
| Event Viewer | `journalctl` | System logs |

### Package Management

| Windows | Linux (apt) | Notes |
|---------|-------------|-------|
| `winget search pkg` | `apt search pkg` | Search |
| `winget install pkg` | `sudo apt install pkg` | Install |
| `winget upgrade --all` | `sudo apt update && sudo apt upgrade` | Update all |
| `winget uninstall pkg` | `sudo apt remove pkg` | Remove |
| Add/Remove Programs | `dpkg -l` | List installed |

### Disk & Storage

| Windows | Linux | Notes |
|---------|-------|-------|
| `diskpart` | `fdisk` | Disk partitioning |
| `chkdsk` | `fsck` | Filesystem check |
| `format` | `mkfs.ext4` | Format |
| Disk Management | `lsblk` + `fdisk` | Disk manager |
| `wmic diskdrive` | `lsblk` | List drives |

---

## Path Differences

```
Windows:                         Linux:
C:\Users\Name\Documents         /home/name/documents
C:\Program Files\App             /usr/local/bin/app or /opt/app
C:\Windows\System32              /usr/sbin
C:\temp                          /tmp
\\server\share                   /mnt/nfs or mount point

# Path separator
Windows: \ (backslash)           Linux: / (forward slash)

# PATH variable separator
Windows: ; (semicolon)           Linux: : (colon)

# Line endings
Windows: \r\n (CRLF)            Linux: \n (LF)
# Convert: dos2unix file.txt  OR  tr -d '\r' < file > clean_file
```

## Environment Variables

```powershell
# Windows (PowerShell)
$env:PATH                        # View PATH
$env:MY_VAR = "value"            # Set (current session)
[System.Environment]::SetEnvironmentVariable("MY_VAR", "value", "User")  # Permanent
```

```bash
# Linux (Bash)
echo $PATH                       # View PATH
export MY_VAR="value"            # Set (current session)
echo 'export MY_VAR="value"' >> ~/.bashrc  # Permanent
source ~/.bashrc                 # Reload
```

## SSH from Windows

```powershell
# PowerShell (SSH is built into Windows 10+)
ssh user@hostname
ssh -i C:\Users\Name\.ssh\id_rsa user@host

# Generate SSH key
ssh-keygen -t ed25519 -C "your@email.com"
# Keys stored in C:\Users\Name\.ssh\

# Copy key to server
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh user@host "cat >> ~/.ssh/authorized_keys"
```

```bash
# Linux
ssh user@hostname
ssh-keygen -t ed25519 -C "your@email.com"
ssh-copy-id user@host     # Copy key (Linux only)
```

## Docker on Windows vs Linux

```
Docker Desktop (Windows)
├── Runs a Linux VM (WSL2 backend)
├── Docker CLI works in both PowerShell and WSL
├── Containers are Linux containers (usually)
└── Volume mounts: //c/Users/Name/project → /mnt/c/Users/Name/project

Docker on Linux
├── Runs natively (no VM!)
├── Better performance
├── Direct access to cgroups, namespaces
└── Volume mounts: /host/path → /container/path

Pro tip: Use WSL2 + Docker Desktop for best Windows experience
```

## Key Concepts Translation

| Windows Concept | Linux Equivalent |
|----------------|------------------|
| Registry | /etc/ config files |
| Active Directory | LDAP/PAM |
| Windows Defender | SELinux, AppArmor |
| PowerShell | Bash |
| IIS | nginx, Apache |
| .exe | ELF binaries (no extension needed) |
| .dll | .so (shared objects) |
| .bat/.ps1 | .sh (shell scripts) |
| Windows Update | apt upgrade / dnf update |
| Blue Screen (BSOD) | Kernel panic |
| Task Manager | top/htop |
| MMC snap-ins | CLI tools |
| COM/DCOM | D-Bus, Unix sockets |
| NTFS | ext4, xfs |
| Drive letters (C:, D:) | Mount points (/mnt/data) |
| UAC prompt | sudo |

---

## Daily Workflow: Dual-OS Developer

```bash
# Morning: Start WSL
wsl

# Navigate to project (stored in Linux filesystem for speed)
cd ~/projects/myapp

# Code with VS Code (opens Windows VS Code connected to WSL)
code .

# Run services
docker compose up -d

# Test
make test

# Deploy (kubectl works in WSL)
kubectl apply -f deploy.yaml

# SSH to servers
ssh production-server

# When done
exit    # Leave WSL (or just close terminal)
```

### Pro Tips

1. **Store code in Linux filesystem** (`/home/user/`), not Windows (`/mnt/c/`). File I/O is 10x faster.
2. **Use `~/.bashrc`** for Linux shell customization (aliases, PATH, etc.)
3. **Use Windows Terminal** — supports multiple tabs (PowerShell, WSL, CMD).
4. **Docker Desktop** uses WSL2 backend — containers run in Linux.
5. **Git** — use Linux git inside WSL for consistency. Configure line endings: `git config --global core.autocrlf input`
