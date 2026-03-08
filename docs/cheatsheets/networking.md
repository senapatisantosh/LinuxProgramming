# Networking Cheat Sheet

## The ip Command (Replaces ifconfig, route, arp)

```bash
# OLD (deprecated)          → NEW (modern)
ifconfig                    → ip addr show
ifconfig eth0 up            → ip link set eth0 up
route -n                    → ip route show
arp -n                      → ip neigh show
netstat -tlnp               → ss -tlnp
```

## Port Reference

### Well-Known Ports

| Port | Protocol | Service |
|------|----------|---------|
| 22 | TCP | SSH |
| 25 | TCP | SMTP |
| 53 | TCP/UDP | DNS |
| 80 | TCP | HTTP |
| 443 | TCP | HTTPS |
| 3306 | TCP | MySQL |
| 5432 | TCP | PostgreSQL |
| 6379 | TCP | Redis |
| 27017 | TCP | MongoDB |

### Kubernetes Ports

| Port | Component | Protocol |
|------|-----------|----------|
| 2379-2380 | etcd | TCP |
| 6443 | API Server | TCP |
| 10250 | Kubelet | TCP |
| 10257 | kube-controller-manager | TCP |
| 10259 | kube-scheduler | TCP |
| 30000-32767 | NodePort range | TCP |
| 4789 | VXLAN (Flannel) | UDP |
| 179 | BGP (Calico) | TCP |
| 9153 | CoreDNS metrics | TCP |

## Quick Debugging Flowchart

```
Can't reach a service?
│
├─ Can you ping the host?
│  ├─ NO → Check: ip route, gateway, DNS
│  └─ YES ↓
│
├─ Can you reach the port?
│  ├─ nc -zv host port
│  ├─ NO → Check: ss -tlnp (is it listening?), iptables -L
│  └─ YES ↓
│
├─ Is DNS working?
│  ├─ nslookup service-name
│  ├─ NO → Check: /etc/resolv.conf, CoreDNS pods
│  └─ YES ↓
│
├─ Is the application responding?
│  ├─ curl -v http://host:port
│  ├─ NO → Check: application logs, health endpoint
│  └─ YES → Issue is elsewhere (TLS, headers, auth)
│
└─ Still stuck?
   ├─ tcpdump -i any port <port>   (see if packets arrive)
   ├─ ss -t state established      (connection state)
   └─ iptables -t nat -L -n -v     (check NAT/DNAT rules)
```

## Common CIDR Blocks

```
10.0.0.0/8       → 16,777,214 hosts  (K8s pod CIDR typical)
172.16.0.0/12    → 1,048,574 hosts   (Docker default)
192.168.0.0/16   → 65,534 hosts      (Home/small office)

10.96.0.0/12     → K8s Service CIDR (default)
10.244.0.0/16    → Flannel pod CIDR (default)
192.168.0.0/16   → Calico pod CIDR (default)
```

## iptables Quick Reference

```bash
# List rules
iptables -L -n -v                    # Filter table
iptables -t nat -L -n -v             # NAT table

# Allow incoming on port
iptables -A INPUT -p tcp --dport 80 -j ACCEPT

# Block an IP
iptables -A INPUT -s 10.0.0.50 -j DROP

# DNAT (port forwarding)
iptables -t nat -A PREROUTING -p tcp --dport 8080 \
  -j DNAT --to-destination 10.244.0.5:80

# SNAT / Masquerade
iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE

# Save / Restore
iptables-save > /etc/iptables/rules.v4
iptables-restore < /etc/iptables/rules.v4

# K8s: see service rules
iptables -t nat -L KUBE-SERVICES -n
iptables -t nat -L KUBE-NODEPORTS -n
```

## DNS Debugging

```bash
# Check resolver config
cat /etc/resolv.conf

# Lookup tools
dig domain.com                     # Full query
dig +short domain.com              # Just answer
dig domain.com @8.8.8.8           # Use specific server
dig -x 1.2.3.4                    # Reverse lookup
dig +trace domain.com             # Full resolution path

# K8s DNS
# Inside a pod:
nslookup kubernetes
nslookup my-svc.my-ns.svc.cluster.local
dig @10.96.0.10 my-svc.default.svc.cluster.local

# CoreDNS logs
kubectl logs -n kube-system -l k8s-app=kube-dns
```

## Network Namespace Commands

```bash
ip netns list                        # List namespaces
ip netns add NAME                    # Create
ip netns del NAME                    # Delete
ip netns exec NAME command           # Run in namespace
ip link set dev veth0 netns NAME     # Move interface to NS

# Enter container's network namespace
nsenter -t $(pidof containerd-shim) -n ip addr show
```

## tcpdump Filters

```bash
tcpdump -i eth0                      # All traffic
tcpdump -i eth0 port 80             # HTTP only
tcpdump -i eth0 host 10.244.0.5     # Specific host
tcpdump -i any 'tcp[tcpflags] & tcp-syn != 0'  # SYN packets
tcpdump -i eth0 -n icmp             # ICMP/ping
tcpdump -w capture.pcap             # Save to file
tcpdump -r capture.pcap             # Read from file
```

## ss (Socket Statistics) Filters

```bash
ss -tlnp                            # TCP listening
ss -ulnp                            # UDP listening
ss -t state established             # Established only
ss -t state time-wait               # TIME_WAIT
ss -tlnp sport = :80                # Source port 80
ss -tnp dport = :443                # Destination port 443
ss -t4                               # IPv4 only
ss -s                                # Summary stats
```
