#!/bin/bash
#==============================================================================
# Lab 4: Linux Networking from Scratch
#==============================================================================

set -e

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

section() { echo -e "\n${GREEN}══ $1 ══${NC}\n"; }
info() { echo -e "${CYAN}► $1${NC}"; }
warn() { echo -e "${YELLOW}  ⚠ $1${NC}"; }

# --------------------------------------------------------------------------
section "1. NETWORK INTERFACES"

info "All interfaces (brief):"
ip -br link show

info "IP addresses:"
ip -br addr show

# --------------------------------------------------------------------------
section "2. ROUTING TABLE"

info "Routing table:"
ip route show

info "Default gateway:"
ip route show default || echo "  No default gateway found"

# --------------------------------------------------------------------------
section "3. DNS CONFIGURATION"

info "DNS resolvers (/etc/resolv.conf):"
cat /etc/resolv.conf 2>/dev/null | grep -v "^#" | grep -v "^$"

info "Name resolution order:"
grep "^hosts:" /etc/nsswitch.conf 2>/dev/null || echo "  nsswitch.conf not found"

# --------------------------------------------------------------------------
section "4. OPEN CONNECTIONS & LISTENING PORTS"

info "Listening TCP ports:"
ss -tlnp 2>/dev/null | head -15 || netstat -tlnp 2>/dev/null | head -15

info "Connection states summary:"
ss -s 2>/dev/null || echo "  ss not available"

# --------------------------------------------------------------------------
section "5. IP FORWARDING STATUS"

info "IPv4 forwarding:"
FWD=$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null)
if [ "$FWD" = "1" ]; then
    echo "  ENABLED (K8s ready)"
else
    echo "  DISABLED"
    warn "K8s requires: sysctl -w net.ipv4.ip_forward=1"
fi

# --------------------------------------------------------------------------
section "6. IPTABLES RULES"

if command -v iptables &>/dev/null; then
    info "Filter table rules:"
    sudo iptables -L -n 2>/dev/null | head -20 || echo "  Need root for iptables"

    info "NAT table rules:"
    sudo iptables -t nat -L -n 2>/dev/null | head -10 || echo "  Need root for iptables"
else
    echo "  iptables not available"
fi

# --------------------------------------------------------------------------
section "7. NETWORK NAMESPACES"

info "Existing network namespaces:"
ip netns list 2>/dev/null || echo "  None found (or need root)"

if [ "$(id -u)" = "0" ]; then
    info "Creating test network namespace..."
    ip netns add test-ns-lab 2>/dev/null || true

    info "Interfaces inside namespace (isolated!):"
    ip netns exec test-ns-lab ip link show 2>/dev/null

    info "Cleaning up..."
    ip netns del test-ns-lab 2>/dev/null || true
else
    warn "Run as root to test network namespace creation"
fi

# --------------------------------------------------------------------------
section "8. ARP TABLE"

info "Known neighbors (ARP cache):"
ip neigh show 2>/dev/null | head -10 || echo "  Empty ARP table"

# --------------------------------------------------------------------------
section "LAB COMPLETE"
echo ""
echo "Key takeaways:"
echo "  1. ip command is the modern Swiss Army knife (replaces ifconfig, route, arp)"
echo "  2. ss replaces netstat for viewing connections"
echo "  3. Every K8s pod gets its own network namespace"
echo "  4. kube-proxy uses iptables NAT rules for Service routing"
echo "  5. IP forwarding must be enabled for K8s nodes"
echo "  6. Bridges + veth pairs + routes = K8s pod networking"
