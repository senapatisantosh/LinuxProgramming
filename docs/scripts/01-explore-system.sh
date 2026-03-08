#!/bin/bash
#==============================================================================
# Lab 1: Explore Your Linux System
# Run: chmod +x 01-explore-system.sh && ./01-explore-system.sh
#==============================================================================

set -e

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

section() {
    echo ""
    echo -e "${GREEN}══════════════════════════════════════════════${NC}"
    echo -e "${GREEN}  $1${NC}"
    echo -e "${GREEN}══════════════════════════════════════════════${NC}"
    echo ""
}

info() {
    echo -e "${CYAN}► $1${NC}"
}

warn() {
    echo -e "${YELLOW}  ⚠ $1${NC}"
}

# --------------------------------------------------------------------------
section "1. KERNEL INFORMATION"

info "Kernel version:"
uname -r

info "Full system info:"
uname -a

info "Kernel architecture:"
uname -m

if [ -f /proc/version ]; then
    info "Kernel build info:"
    cat /proc/version
fi

# --------------------------------------------------------------------------
section "2. SYSTEM IDENTITY"

info "Hostname:"
hostname

info "Current user:"
whoami

info "User ID and groups:"
id

info "Current shell:"
echo "$SHELL"

info "Home directory:"
echo "$HOME"

# --------------------------------------------------------------------------
section "3. CPU INFORMATION"

if [ -f /proc/cpuinfo ]; then
    info "CPU model:"
    grep "model name" /proc/cpuinfo | head -1 | cut -d: -f2 | xargs

    info "CPU cores:"
    grep -c "^processor" /proc/cpuinfo
fi

# --------------------------------------------------------------------------
section "4. MEMORY INFORMATION"

info "Memory usage:"
free -h

if [ -f /proc/meminfo ]; then
    info "Total memory:"
    grep "MemTotal" /proc/meminfo
fi

# --------------------------------------------------------------------------
section "5. DISK INFORMATION"

info "Disk usage:"
df -h / 2>/dev/null || df -h

info "Block devices:"
lsblk 2>/dev/null || echo "lsblk not available"

# --------------------------------------------------------------------------
section "6. INIT SYSTEM"

info "PID 1 (init system):"
ps -p 1 -o comm= 2>/dev/null || echo "Cannot determine init system"

if command -v systemctl &>/dev/null; then
    info "Systemd version:"
    systemctl --version | head -1

    info "Default boot target:"
    systemctl get-default 2>/dev/null || echo "Cannot determine"
fi

# --------------------------------------------------------------------------
section "7. NETWORK BASICS"

info "Network interfaces:"
ip addr show 2>/dev/null | grep -E "^[0-9]|inet " || ifconfig 2>/dev/null | grep -E "^[a-z]|inet "

info "Default gateway:"
ip route show default 2>/dev/null || route -n 2>/dev/null | grep "^0.0.0.0"

info "DNS resolvers:"
cat /etc/resolv.conf 2>/dev/null | grep "nameserver"

# --------------------------------------------------------------------------
section "8. KEY DIRECTORIES"

info "Key Linux directories and their purposes:"
echo "  /           - Root of everything"
echo "  /bin        - Essential user commands (ls, cp, mv)"
echo "  /sbin       - System admin commands (iptables, fdisk)"
echo "  /etc        - Configuration files"
echo "  /var        - Variable data (logs, databases)"
echo "  /var/log    - Log files"
echo "  /tmp        - Temporary files (cleared on reboot)"
echo "  /proc       - Virtual FS: process & kernel info"
echo "  /sys        - Virtual FS: hardware & kernel objects"
echo "  /dev        - Device files"
echo "  /home       - User home directories"
echo "  /opt        - Optional/third-party software"
echo "  /usr        - User system resources (shared)"

# --------------------------------------------------------------------------
section "9. K8s READINESS CHECK"

info "Checking if this system is K8s-ready:"

echo -n "  IP forwarding: "
if [ "$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null)" = "1" ]; then
    echo "ENABLED"
else
    echo "DISABLED (K8s needs this!)"
    warn "Enable with: sudo sysctl -w net.ipv4.ip_forward=1"
fi

echo -n "  br_netfilter module: "
if lsmod 2>/dev/null | grep -q br_netfilter; then
    echo "LOADED"
else
    echo "NOT LOADED"
    warn "Load with: sudo modprobe br_netfilter"
fi

echo -n "  containerd: "
if command -v containerd &>/dev/null; then
    echo "INSTALLED ($(containerd --version 2>/dev/null || echo 'version unknown'))"
else
    echo "NOT INSTALLED"
fi

echo -n "  kubectl: "
if command -v kubectl &>/dev/null; then
    echo "INSTALLED ($(kubectl version --client --short 2>/dev/null || echo 'version unknown'))"
else
    echo "NOT INSTALLED"
fi

# --------------------------------------------------------------------------
section "LAB COMPLETE"
echo "You've explored the fundamental building blocks of your Linux system."
echo "These same primitives power every Kubernetes node."
echo ""
echo "Next: Part 2 - File System & Permissions"
