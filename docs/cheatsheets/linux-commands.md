# Linux Command Cheat Sheet

> Quick reference organized by category. Print this out or bookmark it.

---

## Navigation & Files

```bash
pwd                          # Where am I?
cd /path/to/dir              # Go to directory
cd ~                         # Home directory
cd -                         # Previous directory
ls -lah                      # List all, long format, human sizes
ls -lt                       # Sort by time
tree -L 2                    # Directory tree (2 levels)

mkdir -p a/b/c               # Create nested directories
touch file.txt               # Create file / update timestamp
cp -r src/ dst/              # Copy recursive
mv old new                   # Move/rename
rm -rf dir/                  # Remove recursively (CAREFUL!)
ln -s target linkname        # Symbolic link

find / -name "*.conf"        # Find files by name
find / -size +100M           # Find large files
find / -mtime -1             # Modified in last day
locate filename              # Fast search (needs updatedb)
which command                # Where is a binary?
```

## Reading & Searching Files

```bash
cat file                     # Print entire file
less file                    # Paginated viewer (q to quit)
head -20 file                # First 20 lines
tail -20 file                # Last 20 lines
tail -f /var/log/syslog      # Follow log in real-time

grep "pattern" file          # Search in file
grep -r "pattern" /dir/      # Recursive search
grep -i "pattern" file       # Case-insensitive
grep -c "pattern" file       # Count matches
grep -v "pattern" file       # Invert (exclude)
grep -A3 -B1 "ERROR" file   # Context lines

wc -l file                   # Count lines
diff file1 file2             # Compare files
file somefile                # Detect file type
stat file                    # Full file details
```

## Permissions & Ownership

```bash
chmod 755 file               # rwxr-xr-x
chmod 644 file               # rw-r--r--
chmod 600 file               # rw------- (SSH keys!)
chmod +x script.sh           # Add execute
chmod -R 755 dir/            # Recursive

chown user:group file        # Change owner
chown -R user:group dir/     # Recursive
chgrp group file             # Change group only

id                           # Current user UID/GID
whoami                       # Current username
groups                       # Current groups
sudo -i                      # Root shell
su - username                # Switch user
```

## Process Management

```bash
ps aux                       # All processes
ps -ef --forest              # Process tree
top                          # Real-time monitor
htop                         # Better monitor

kill PID                     # SIGTERM (graceful)
kill -9 PID                  # SIGKILL (force)
kill -HUP PID                # Reload config
killall name                 # Kill by name
pkill -f "pattern"           # Kill by command pattern

jobs                         # Background jobs
bg %1                        # Resume in background
fg %1                        # Bring to foreground
nohup cmd &                  # Survive terminal close

nice -n 10 command           # Run with lower priority
renice +5 -p PID             # Change priority

strace -p PID                # Trace system calls
lsof -p PID                  # Open files by process
```

## Networking

```bash
# === Interface & IP ===
ip addr show                 # Show all interfaces/IPs
ip -br addr show             # Brief format
ip link show                 # Link layer info
ip route show                # Routing table
ip neigh show                # ARP table

# === DNS ===
dig domain.com               # DNS lookup
dig +short domain.com        # Just the IP
nslookup domain.com          # Simple lookup
cat /etc/resolv.conf         # DNS config

# === Connections ===
ss -tunapl                   # All connections + processes
ss -tlnp                     # Listening TCP ports
ss -s                        # Connection summary
curl -v URL                  # HTTP with details
curl -o /dev/null -s -w "%{http_code}" URL  # Just status code
wget URL                     # Download file
nc -zv host port             # Test port connectivity

# === Debugging ===
ping -c 4 host               # ICMP test
traceroute host              # Route tracing
mtr host                     # Continuous traceroute
tcpdump -i eth0 -n           # Capture packets
tcpdump -i any port 53       # DNS traffic
tcpdump -w cap.pcap          # Save for Wireshark

# === Firewall ===
iptables -L -n -v            # List filter rules
iptables -t nat -L -n        # List NAT rules
iptables -A INPUT -p tcp --dport 80 -j ACCEPT
iptables -A INPUT -j DROP
```

## Disk & Filesystem

```bash
df -h                        # Disk usage (filesystems)
df -i                        # Inode usage
du -sh /path/*               # Directory sizes
du -sh --max-depth=1 /       # Top-level sizes
lsblk                        # Block devices
mount                        # Mounted filesystems
fdisk -l                     # Partition info
iostat -x 1                  # Disk I/O stats
```

## System Information

```bash
uname -a                     # Full system info
uname -r                     # Kernel version
hostname                     # Machine name
uptime                       # Uptime and load
free -h                      # Memory usage
lscpu                        # CPU info
cat /proc/cpuinfo            # Detailed CPU
cat /proc/meminfo            # Detailed memory
dmesg | tail                 # Kernel messages
lsmod                        # Loaded kernel modules
sysctl -a                    # Kernel parameters
```

## systemd Service Management

```bash
systemctl status svc         # Service status
systemctl start svc          # Start service
systemctl stop svc           # Stop service
systemctl restart svc        # Restart service
systemctl enable svc         # Enable at boot
systemctl disable svc        # Disable at boot
systemctl list-units --failed # Failed services

journalctl -u svc            # Service logs
journalctl -u svc -f         # Follow logs
journalctl -p err            # Error-level only
journalctl --since "1h ago"  # Last hour
systemd-analyze blame        # Slow boot services
```

## Text Processing

```bash
# sed
sed 's/old/new/g' file       # Replace all
sed -i 's/old/new/g' file    # In-place replace
sed -n '10,20p' file         # Print lines 10-20
sed '/pattern/d' file        # Delete matching lines

# awk
awk '{print $1, $3}' file    # Print columns 1,3
awk -F: '{print $1}' /etc/passwd  # Custom delimiter
awk '$3 > 1000' file         # Filter by condition
awk '{sum+=$1} END{print sum}' # Sum column

# sort & uniq
sort file | uniq -c | sort -rn  # Count unique, sort desc
sort -t: -k3 -n /etc/passwd # Sort by field 3 numerically

# cut & tr
cut -d: -f1,3 /etc/passwd   # Extract fields
tr 'A-Z' 'a-z'              # Lowercase
tr -d '\r'                   # Remove Windows line endings

# xargs
find . -name "*.log" | xargs rm
echo "a b c" | xargs -n1    # One arg per line
```

## Archives & Compression

```bash
tar czf archive.tar.gz dir/  # Create gzipped tar
tar xzf archive.tar.gz       # Extract gzipped tar
tar xzf archive.tar.gz -C /dest/  # Extract to specific dir
tar tf archive.tar.gz         # List contents

gzip file                    # Compress (replaces original)
gunzip file.gz               # Decompress
zcat file.gz                 # View without decompressing

zip -r archive.zip dir/      # Create zip
unzip archive.zip            # Extract zip
```

## SSH & Remote

```bash
ssh user@host                # Connect
ssh -i key.pem user@host     # With key file
ssh -p 2222 user@host        # Custom port
ssh -L 8080:localhost:80 user@host  # Local port forward
ssh -R 8080:localhost:80 user@host  # Remote port forward

scp file user@host:/path     # Copy to remote
scp user@host:/path file     # Copy from remote
scp -r dir/ user@host:/path  # Copy directory

rsync -avz dir/ user@host:/path  # Sync directory
rsync -avz --delete src/ dst/    # Mirror (delete extra)
```

## Docker Quick Reference

```bash
docker ps                    # Running containers
docker ps -a                 # All containers
docker images                # Local images
docker run -d --name x img   # Run detached
docker exec -it x bash       # Shell into container
docker logs -f x             # Follow logs
docker stop x                # Stop (SIGTERM)
docker rm -f x               # Force remove
docker build -t name .       # Build image
docker push registry/img:tag # Push to registry
docker stats                 # Live resource usage
docker system prune -a       # Clean everything
```

## kubectl Quick Reference

```bash
kubectl get pods             # List pods
kubectl get pods -o wide     # With IPs and nodes
kubectl get all              # All resources
kubectl describe pod name    # Detailed info
kubectl logs pod [-c container]  # Container logs
kubectl logs pod -f          # Follow logs
kubectl exec -it pod -- sh   # Shell into pod
kubectl apply -f file.yaml   # Apply manifest
kubectl delete -f file.yaml  # Delete manifest
kubectl port-forward pod 8080:80  # Local port forward
kubectl top pods             # Resource usage
kubectl get events --sort-by='.lastTimestamp'  # Recent events
kubectl rollout status deploy/name  # Deployment status
kubectl rollout undo deploy/name    # Rollback
```

## One-Liners

```bash
# Find and kill process on port 8080
kill $(lsof -t -i:8080)

# Watch command output refresh every 2s
watch -n 2 "kubectl get pods"

# Quick HTTP server
python3 -m http.server 8080

# Generate random password
openssl rand -base64 24

# Check which process uses most memory
ps aux --sort=-%mem | head -5

# Find files modified in last hour
find / -mmin -60 -type f 2>/dev/null

# Disk usage sorted
du -sh /* 2>/dev/null | sort -rh | head -10

# Count files by extension
find . -type f | sed 's/.*\.//' | sort | uniq -c | sort -rn

# Monitor file changes
inotifywait -m -r /path/to/dir

# Parallel SSH (with GNU parallel)
parallel -j 10 ssh {} hostname ::: host1 host2 host3
```
