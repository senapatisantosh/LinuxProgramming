# Part 4: Linux Networking from Scratch

This is the **most important chapter for Kubernetes**. Every K8s networking concept — Services, Ingress, CNI, kube-proxy — is built on Linux networking primitives.

## Table of Contents
- [The OSI & TCP/IP Model](#the-osi--tcpip-model)
- [Network Interfaces](#network-interfaces)
- [IP Addresses & Subnets](#ip-addresses--subnets)
- [Routing](#routing)
- [DNS](#dns)
- [TCP & UDP Deep Dive](#tcp--udp-deep-dive)
- [Sockets](#sockets)
- [iptables & netfilter](#iptables--netfilter)
- [Network Namespaces](#network-namespaces)
- [Virtual Ethernet (veth) Pairs](#virtual-ethernet-veth-pairs)
- [Linux Bridges](#linux-bridges)
- [VXLAN & Overlay Networks](#vxlan--overlay-networks)
- [Network Debugging](#network-debugging)
- [K8s Networking Connection](#k8s-networking-connection)

---

## The OSI & TCP/IP Model

```
OSI Model          TCP/IP Model       Linux Tools            K8s Concept
─────────          ────────────       ───────────            ───────────
7. Application ─┐                     curl, wget             Ingress, Service
6. Presentation  ├─ Application       openssl                TLS termination
5. Session      ─┘                    ss, netstat            Service sessions

4. Transport    ── Transport          iptables, ss           kube-proxy, NodePort
                                      tcp/udp sockets        Service (ClusterIP)

3. Network      ── Internet           ip route, ping         Pod CIDR, CNI
                                      iptables, nftables     Network Policies

2. Data Link    ─┐                    ip link, bridge        veth pairs, bridges
1. Physical      ├─ Network Access    ethtool                Node NIC
                 ─┘
```

### See it in your system

```bash
# Layer 2: Data link (MAC addresses, interfaces)
ip link show

# Layer 3: Network (IP addresses)
ip addr show

# Layer 3: Routing table
ip route show

# Layer 4: Open connections
ss -tunapl

# Layer 7: Test application connectivity
curl -v https://example.com
```

---

## Network Interfaces

```bash
# List all interfaces
ip link show
ip -br link show    # Brief format

# Detailed interface info
ip addr show eth0
ip -s link show eth0   # With statistics

# Interface types you'll encounter:
# lo        - Loopback (127.0.0.1)
# eth0      - Physical ethernet
# ens3      - Physical (new naming)
# wlan0     - WiFi
# docker0   - Docker bridge
# cni0      - K8s CNI bridge
# veth*     - Virtual ethernet (container endpoints)
# flannel.1 - Flannel VXLAN interface
# calico*   - Calico interfaces

# Bring interface up/down
sudo ip link set eth0 up
sudo ip link set eth0 down

# Set IP address
sudo ip addr add 192.168.1.100/24 dev eth0
sudo ip addr del 192.168.1.100/24 dev eth0

# Set MTU
sudo ip link set eth0 mtu 9000
```

---

## IP Addresses & Subnets

### CIDR Notation

```
IP Address:     192.168.1.100
Subnet Mask:    255.255.255.0   = /24

Binary breakdown of /24:
Network part:   192.168.1.  (first 24 bits)
Host part:              .100 (last 8 bits)

192.168.1.0/24 means:
  Network:      192.168.1.0
  First host:   192.168.1.1
  Last host:    192.168.1.254
  Broadcast:    192.168.1.255
  Total hosts:  254 (2^8 - 2)
```

### Common Subnets

| CIDR | Subnet Mask | Hosts | Use Case |
|------|-------------|-------|----------|
| /8 | 255.0.0.0 | 16M | `10.0.0.0/8` — K8s pod CIDR |
| /16 | 255.255.0.0 | 65K | `172.16.0.0/16` — Docker default |
| /24 | 255.255.255.0 | 254 | Typical LAN subnet |
| /32 | 255.255.255.255 | 1 | Single host (pod IP) |

### Private IP Ranges (RFC 1918)

```
10.0.0.0/8        ← K8s typically uses this for pods
172.16.0.0/12     ← Docker default bridge
192.168.0.0/16    ← Home networks, some K8s setups
```

```bash
# Calculate subnets
ipcalc 10.244.0.0/16    # (install: apt install ipcalc)

# See your IP configuration
ip addr show
hostname -I              # Just the IP addresses
```

---

## Routing

### How Routing Works

```
Packet destination: 10.244.1.5

Routing table lookup:
  1. 10.244.1.0/24 → via 192.168.1.20 (specific route)  ✓ MATCH
  2. 10.244.0.0/16 → via 192.168.1.1  (broader route)
  3. 0.0.0.0/0     → via 192.168.1.1  (default gateway)

Rule: Most specific match wins (longest prefix match)
```

```bash
# View routing table
ip route show
# default via 192.168.1.1 dev eth0
# 10.244.0.0/24 dev cni0 proto kernel scope link
# 10.244.1.0/24 via 192.168.1.20 dev eth0
# 172.17.0.0/16 dev docker0 proto kernel scope link

# Add a route
sudo ip route add 10.244.2.0/24 via 192.168.1.30

# Delete a route
sudo ip route del 10.244.2.0/24

# Add default gateway
sudo ip route add default via 192.168.1.1

# Trace the route to a destination
traceroute 8.8.8.8
# or
tracepath 8.8.8.8

# Which route will a packet take?
ip route get 10.244.1.5
```

### IP Forwarding (Required for K8s!)

```bash
# Check if IP forwarding is enabled
cat /proc/sys/net/ipv4/ip_forward
# 0 = disabled, 1 = enabled

# Enable (temporary)
sudo sysctl -w net.ipv4.ip_forward=1

# Enable (permanent)
echo "net.ipv4.ip_forward = 1" | sudo tee /etc/sysctl.d/k8s.conf
sudo sysctl --system
```

> **K8s**: Every K8s node acts as a router. It forwards packets between pods, services, and external networks. IP forwarding MUST be enabled.

---

## DNS

### How DNS Resolution Works in Linux

```
Application calls getaddrinfo("google.com")
        │
        ▼
┌──────────────────────┐
│  /etc/nsswitch.conf  │  ← Determines lookup order
│  hosts: files dns    │  ← "files first, then dns"
└──────────┬───────────┘
           │
     ┌─────┴──────┐
     ▼            ▼
┌──────────┐  ┌──────────────┐
│/etc/hosts│  │/etc/resolv.conf│  ← DNS server list
│(static)  │  │nameserver 8.8.8.8│
└──────────┘  └───────┬────────┘
                      │
                      ▼
              DNS recursive query
              (to nameserver)
```

```bash
# Check DNS configuration
cat /etc/resolv.conf
# nameserver 8.8.8.8
# search example.com

# Check lookup order
cat /etc/nsswitch.conf | grep hosts
# hosts: files dns

# Static host entries
cat /etc/hosts
# 127.0.0.1  localhost
# 192.168.1.10  myserver

# DNS lookup tools
nslookup google.com
dig google.com
dig +short google.com
dig google.com @8.8.8.8       # Query specific DNS server
host google.com

# Resolve using system resolver (respects /etc/hosts)
getent hosts google.com

# DNS trace (full resolution path)
dig +trace google.com

# Reverse DNS
dig -x 8.8.8.8
```

### DNS in Kubernetes

```
Pod DNS resolution:

Pod makes request to "my-service"
        │
        ▼
Container's /etc/resolv.conf:
  nameserver 10.96.0.10          ← CoreDNS ClusterIP
  search default.svc.cluster.local svc.cluster.local cluster.local
        │
        ▼
Query: my-service.default.svc.cluster.local
        │
        ▼
CoreDNS resolves → Service ClusterIP (10.96.x.x)
        │
        ▼
kube-proxy/iptables → Pod IP (10.244.x.x)
```

```bash
# Inside a K8s pod:
cat /etc/resolv.conf
# nameserver 10.96.0.10
# search default.svc.cluster.local svc.cluster.local cluster.local

# This is why you can use short names:
# "my-service"        → my-service.default.svc.cluster.local
# "my-service.prod"   → my-service.prod.svc.cluster.local
```

---

## TCP & UDP Deep Dive

### TCP Three-Way Handshake

```
Client                          Server
  │                               │
  │──── SYN (seq=100) ──────────►│  1. Client initiates
  │                               │
  │◄─── SYN-ACK (seq=300,       │  2. Server acknowledges
  │      ack=101) ───────────────│
  │                               │
  │──── ACK (seq=101,            │  3. Client confirms
  │      ack=301) ──────────────►│
  │                               │
  │         CONNECTION            │
  │        ESTABLISHED            │
  │                               │
  │◄────── DATA ─────────────────│  4. Data transfer
  │──────► DATA ────────────────►│
  │                               │
  │──── FIN ────────────────────►│  5. Connection teardown
  │◄─── FIN-ACK ────────────────│
  │──── ACK ────────────────────►│
```

### TCP vs UDP

| Feature | TCP | UDP |
|---------|-----|-----|
| Connection | Connection-oriented | Connectionless |
| Reliability | Guaranteed delivery | Best-effort |
| Ordering | Ordered | Unordered |
| Speed | Slower (overhead) | Faster |
| Use case | HTTP, SSH, DB | DNS, video, gaming |
| K8s | Most services | CoreDNS, some streaming |

### Important Ports

```
Port    Protocol    Service          K8s Use
──────  ─────────   ────────         ──────────
22      TCP         SSH              Node access
53      TCP/UDP     DNS              CoreDNS
80      TCP         HTTP             Ingress
443     TCP         HTTPS            Ingress, API server
2379    TCP         etcd client      K8s etcd
2380    TCP         etcd peer        K8s etcd
6443    TCP         K8s API          API server
10250   TCP         Kubelet API      kubelet
10251   TCP         kube-scheduler   Scheduler
10252   TCP         controller-mgr   Controller
30000-  TCP         NodePort range   NodePort services
 32767
```

---

## Sockets

Sockets are the API for network communication. Everything goes through sockets.

```bash
# See all listening sockets
ss -tlnp        # TCP listening, numeric, show process
ss -ulnp        # UDP listening
ss -tunapl      # All: TCP+UDP, listening+connected, all, show process

# Key columns:
# State    Recv-Q  Send-Q  Local Address:Port   Peer Address:Port  Process
# LISTEN   0       128     0.0.0.0:22           0.0.0.0:*          sshd
# ESTAB    0       0       10.0.0.5:22          10.0.0.1:52340     sshd

# Filter by state
ss -t state established
ss -t state listening
ss -t state time-wait

# Filter by port
ss -tlnp sport = :80
ss -tnp dport = :443

# Count connections per state
ss -t | awk '{print $1}' | sort | uniq -c | sort -rn

# Socket statistics
ss -s
```

### Socket Files (Unix Domain Sockets)

```bash
# Unix sockets — inter-process communication on same machine
ss -xlnp     # List Unix sockets

# Important K8s sockets:
ls -la /var/run/containerd/containerd.sock   # Container runtime
ls -la /var/run/docker.sock                   # Docker (if used)
# These are how kubelet talks to the container runtime!
```

---

## iptables & netfilter

**iptables** is the Linux firewall. It's also how **kube-proxy implements Services**.

### Architecture

```
                          INCOMING PACKET
                               │
                               ▼
                        ┌─────────────┐
                        │  PREROUTING │  ← DNAT happens here
                        │  (nat)      │    (K8s Service → Pod IP)
                        └──────┬──────┘
                               │
                    ┌──────────┴──────────┐
                    │  Routing Decision   │
                    │  Is it for me?      │
                    └──┬──────────────┬───┘
                       │              │
                  FOR ME          FORWARD (not for me)
                       │              │
                       ▼              ▼
                ┌───────────┐  ┌───────────┐
                │  INPUT    │  │  FORWARD  │  ← Filtering
                │  (filter) │  │  (filter) │
                └─────┬─────┘  └─────┬─────┘
                      │              │
                      ▼              │
                 Local Process       │
                      │              │
                      ▼              │
                ┌───────────┐        │
                │  OUTPUT   │        │
                │  (filter) │        │
                └─────┬─────┘        │
                      │              │
                      └──────┬───────┘
                             ▼
                      ┌─────────────┐
                      │ POSTROUTING │  ← SNAT/Masquerade
                      │ (nat)       │    happens here
                      └──────┬──────┘
                             │
                             ▼
                       OUTGOING PACKET
```

### iptables Commands

```bash
# List all rules
sudo iptables -L -n -v              # Filter table (default)
sudo iptables -t nat -L -n -v       # NAT table
sudo iptables -t mangle -L -n -v    # Mangle table

# List with line numbers (for deletion)
sudo iptables -L -n --line-numbers

# === Common Rules ===

# Allow incoming SSH
sudo iptables -A INPUT -p tcp --dport 22 -j ACCEPT

# Allow established connections
sudo iptables -A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# Drop all other incoming
sudo iptables -A INPUT -j DROP

# Allow specific IP
sudo iptables -A INPUT -s 192.168.1.100 -j ACCEPT

# Port forwarding (DNAT)
sudo iptables -t nat -A PREROUTING -p tcp --dport 8080 \
  -j DNAT --to-destination 10.244.0.5:80

# Masquerade outgoing (SNAT)
sudo iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE

# Delete a rule by line number
sudo iptables -D INPUT 3

# Flush all rules
sudo iptables -F

# Save rules (persist across reboot)
sudo iptables-save > /etc/iptables/rules.v4
sudo iptables-restore < /etc/iptables/rules.v4
```

### How kube-proxy Uses iptables

```bash
# See K8s-created iptables rules (on a K8s node):
sudo iptables -t nat -L KUBE-SERVICES -n
# These rules translate Service ClusterIP → Pod IP

# Example: Service 10.96.0.10:53 → Pod 10.244.0.5:53
# -A KUBE-SERVICES -d 10.96.0.10/32 -p tcp --dport 53
#   -j KUBE-SVC-ERIFXISQEP7F7OF4
# -A KUBE-SVC-ERIFXISQEP7F7OF4
#   -j KUBE-SEP-XYZ  (statistic mode random probability 0.5)
# -A KUBE-SEP-XYZ -p tcp
#   -j DNAT --to-destination 10.244.0.5:53
```

---

## Network Namespaces

Network namespaces give each container its own isolated network stack. This is the foundation of pod networking.

```bash
# List network namespaces
ip netns list
# or
ls /var/run/netns/

# Create a network namespace
sudo ip netns add red
sudo ip netns add blue

# Run command in a namespace
sudo ip netns exec red ip addr show
sudo ip netns exec red ip link show
# → Only sees loopback! Completely isolated.

# Each namespace has its own:
# - Interfaces
# - IP addresses
# - Routing table
# - iptables rules
# - /proc/net/*
```

### Build Pod Networking from Scratch

This is exactly what CNI plugins do:

```bash
# === Step 1: Create namespaces (simulate two pods) ===
sudo ip netns add pod-a
sudo ip netns add pod-b

# === Step 2: Create veth pairs (virtual cables) ===
sudo ip link add veth-a type veth peer name veth-a-br
sudo ip link add veth-b type veth peer name veth-b-br

# === Step 3: Assign one end to each namespace ===
sudo ip link set veth-a netns pod-a
sudo ip link set veth-b netns pod-b

# === Step 4: Create a bridge (like a virtual switch) ===
sudo ip link add br0 type bridge
sudo ip link set br0 up

# === Step 5: Connect bridge ends ===
sudo ip link set veth-a-br master br0
sudo ip link set veth-b-br master br0
sudo ip link set veth-a-br up
sudo ip link set veth-b-br up

# === Step 6: Assign IPs inside namespaces ===
sudo ip netns exec pod-a ip addr add 10.244.0.2/24 dev veth-a
sudo ip netns exec pod-a ip link set veth-a up
sudo ip netns exec pod-a ip link set lo up

sudo ip netns exec pod-b ip addr add 10.244.0.3/24 dev veth-b
sudo ip netns exec pod-b ip link set veth-b up
sudo ip netns exec pod-b ip link set lo up

# === Step 7: Test connectivity ===
sudo ip netns exec pod-a ping -c 2 10.244.0.3
# PING 10.244.0.3: 64 bytes from 10.244.0.3: icmp_seq=1 ttl=64

# === You just built K8s pod networking! ===
```

```
The topology you built:

  ┌──────────────┐           ┌──────────────┐
  │   pod-a      │           │   pod-b      │
  │  10.244.0.2  │           │  10.244.0.3  │
  │    veth-a    │           │    veth-b    │
  └──────┬───────┘           └──────┬───────┘
         │                          │
    veth-a-br                  veth-b-br
         │                          │
    ┌────┴──────────────────────────┴────┐
    │            br0 (bridge)            │
    │        Virtual L2 Switch           │
    └────────────────────────────────────┘
```

### Cleanup

```bash
sudo ip netns del pod-a
sudo ip netns del pod-b
sudo ip link del br0
```

---

## Virtual Ethernet (veth) Pairs

veth pairs are virtual cables — packets in one end come out the other.

```bash
# Create a veth pair
sudo ip link add veth0 type veth peer name veth1

# They always come in pairs
ip link show type veth

# They're the tunnel between a container's network namespace
# and the host/bridge
```

```
Host Network Namespace          Container Network Namespace
┌─────────────────────┐        ┌─────────────────────┐
│                     │        │                     │
│  veth-host  ◄──────────────────►  eth0            │
│  (on bridge)        │  veth  │  (inside container) │
│                     │  pair  │  10.244.0.5         │
└─────────────────────┘        └─────────────────────┘
```

---

## Linux Bridges

A Linux bridge is a virtual Layer 2 switch.

```bash
# Create a bridge
sudo ip link add mybridge type bridge
sudo ip link set mybridge up
sudo ip addr add 10.244.0.1/24 dev mybridge

# Connect interfaces to the bridge
sudo ip link set veth-host master mybridge

# See bridge details
bridge link show
brctl show          # older tool, requires bridge-utils

# See MAC address table (like a real switch)
bridge fdb show dev mybridge
```

> **K8s Connection**: CNI plugins like Flannel (host-gw mode) and Calico create bridges on each node. `cni0` or `cbr0` is the bridge that all pods on a node connect to.

---

## VXLAN & Overlay Networks

When pods on **different nodes** need to communicate, you need an overlay network.

```
Node 1 (192.168.1.10)              Node 2 (192.168.1.20)
┌──────────────────────┐          ┌──────────────────────┐
│ Pod A: 10.244.0.5    │          │ Pod B: 10.244.1.8    │
│         │            │          │         │            │
│    ┌────┴────┐       │          │    ┌────┴────┐       │
│    │  Bridge │       │          │    │  Bridge │       │
│    └────┬────┘       │          │    └────┬────┘       │
│         │            │          │         │            │
│    ┌────┴─────┐      │          │    ┌────┴─────┐      │
│    │  VXLAN   │      │          │    │  VXLAN   │      │
│    │  Tunnel  │      │          │    │  Tunnel  │      │
│    └────┬─────┘      │          │    └────┬─────┘      │
│         │            │          │         │            │
│    ┌────┴────┐       │          │    ┌────┴────┐       │
│    │  eth0   │       │          │    │  eth0   │       │
│    └────┬────┘       │          │    └────┬────┘       │
└─────────┼────────────┘          └─────────┼────────────┘
          │                                 │
          └───── Physical Network ──────────┘
                (192.168.1.0/24)

Original packet:  [Pod A IP → Pod B IP] [data]
Encapsulated:     [Node 1 IP → Node 2 IP] [VXLAN header] [Pod A IP → Pod B IP] [data]
```

```bash
# Create VXLAN interface
sudo ip link add vxlan0 type vxlan id 42 \
  dev eth0 \
  dstport 4789 \
  local 192.168.1.10

# This is what Flannel (vxlan mode) does on each K8s node
```

---

## Network Debugging

### The Debugging Toolkit

```bash
# === Connectivity ===
ping 10.244.0.5                  # ICMP reachability
ping -c 4 -W 2 google.com       # 4 packets, 2s timeout

# === DNS ===
nslookup kubernetes.default      # Quick DNS test
dig kubernetes.default.svc.cluster.local
host my-service

# === Port Testing ===
telnet 10.96.0.1 443             # Test TCP port
nc -zv 10.96.0.1 443             # Netcat port scan
nc -zv 10.96.0.1 80-8080         # Port range scan

# === HTTP Testing ===
curl -v http://10.96.0.1:80      # Verbose HTTP
curl -k https://10.96.0.1:443    # Skip TLS verification
curl -o /dev/null -s -w "%{http_code}\n" http://service  # Just status code

# === Routing ===
traceroute 10.244.1.5
ip route get 10.244.1.5          # Which route will be used?

# === Connection Stats ===
ss -tunapl                       # All connections with processes
ss -s                            # Summary statistics
ss -t state time-wait | wc -l   # Count TIME_WAIT connections

# === Packet Capture ===
sudo tcpdump -i eth0 -n         # All traffic on eth0
sudo tcpdump -i any port 53     # DNS traffic on all interfaces
sudo tcpdump -i cni0 -n icmp    # ICMP on K8s bridge
sudo tcpdump -i eth0 -w capture.pcap  # Save for Wireshark

# === Interface Stats ===
ip -s link show eth0             # Packet/error counters
cat /proc/net/dev                # All interface stats

# === ARP ===
ip neigh show                    # ARP table (MAC addresses)
arp -n                           # Same, older tool

# === Advanced: Network Namespace Debugging ===
# Find container's network namespace
CONTAINER_PID=$(docker inspect --format '{{.State.Pid}}' container_name)
sudo nsenter -t $CONTAINER_PID -n ip addr show
sudo nsenter -t $CONTAINER_PID -n ss -tlnp
sudo nsenter -t $CONTAINER_PID -n iptables -L -n
```

---

## K8s Networking Connection

### The Big Picture

```
┌─────────────────────────────────────────────────────────────────┐
│                    K8s NETWORKING MODEL                          │
│                                                                 │
│  Rule 1: Every pod gets its own IP address                     │
│  Rule 2: Pods can communicate with all other pods without NAT  │
│  Rule 3: Nodes can communicate with all pods without NAT       │
│  Rule 4: The IP a pod sees itself as = IP others see it as     │
│                                                                 │
│  ALL of this is implemented with Linux primitives:              │
│    veth pairs + bridges + routes + iptables + VXLAN/BGP        │
└─────────────────────────────────────────────────────────────────┘
```

### Full Mapping

| Linux Primitive | K8s Concept | How It's Used |
|----------------|-------------|---------------|
| Network namespace | Pod network isolation | Each pod = own netns |
| veth pair | Pod-to-bridge connection | CNI creates these |
| Linux bridge | Node-level pod connectivity | `cni0`, `cbr0` |
| IP routes | Cross-node pod routing | Per-node routes |
| iptables DNAT | Service → Pod translation | kube-proxy rules |
| iptables MASQUERADE | Pod → external SNAT | Outbound traffic |
| VXLAN/IPIP tunnels | Overlay networking | Flannel, Calico |
| DNS (`/etc/resolv.conf`) | Service discovery | CoreDNS |
| IP forwarding | Node routing | `net.ipv4.ip_forward=1` |
| `conntrack` | Connection tracking | Session affinity |

### K8s Service Types — Linux Implementation

```yaml
# ClusterIP (default) — iptables DNAT
apiVersion: v1
kind: Service
metadata:
  name: my-service
spec:
  type: ClusterIP          # Virtual IP, iptables rules
  selector:
    app: my-app
  ports:
  - port: 80               # Service port
    targetPort: 8080        # Pod port

# NodePort — iptables on every node
# Opens a port (30000-32767) on EVERY node
spec:
  type: NodePort
  ports:
  - port: 80
    targetPort: 8080
    nodePort: 30080         # iptables: node:30080 → pod:8080

# LoadBalancer — Cloud LB + NodePort + ClusterIP
spec:
  type: LoadBalancer        # Cloud creates external LB
                            # LB → NodePort → ClusterIP → Pod
```

### K8s NetworkPolicy — iptables Rules

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: deny-all-ingress
spec:
  podSelector: {}           # Applies to all pods in namespace
  policyTypes:
  - Ingress                 # Control incoming traffic
  ingress: []               # Empty = deny all
  # This translates to iptables DROP rules!
```

---

## Hands-On Lab

```bash
chmod +x docs/scripts/04-networking-lab.sh
./docs/scripts/04-networking-lab.sh
```

---

**Previous**: [← Part 3 - Process Management](03-process-management.md) | **Next**: [Part 5 - Shell Scripting & Automation →](05-shell-scripting.md)
