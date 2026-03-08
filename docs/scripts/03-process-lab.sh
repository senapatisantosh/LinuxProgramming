#!/bin/bash
#==============================================================================
# Lab 3: Process Management
#==============================================================================

set -e

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

section() { echo -e "\n${GREEN}══ $1 ══${NC}\n"; }
info() { echo -e "${CYAN}► $1${NC}"; }

# --------------------------------------------------------------------------
section "1. PROCESS BASICS"

info "Current shell PID: $$"
info "Current shell's parent PID: $PPID"
info "Current user: $(whoami)"

info "Process tree (top):"
pstree -p | head -15

# --------------------------------------------------------------------------
section "2. PROCESS STATES"

info "Process state counts:"
ps aux | awk 'NR>1 {print $8}' | sort | uniq -c | sort -rn

info "Looking for zombies:"
ZOMBIES=$(ps aux | awk '$8=="Z"' | wc -l)
echo "  Zombie processes: $ZOMBIES"

# --------------------------------------------------------------------------
section "3. SIGNALS DEMO"

info "Starting a background sleep process..."
sleep 300 &
BG_PID=$!
echo "  Background process PID: $BG_PID"

info "Checking it's alive:"
ps -p $BG_PID -o pid,stat,comm

info "Sending SIGTERM (graceful kill):"
kill $BG_PID 2>/dev/null && echo "  SIGTERM sent. Process terminated." || echo "  Already dead."
sleep 0.5

info "Verifying it's gone:"
ps -p $BG_PID -o pid,stat,comm 2>/dev/null || echo "  Process $BG_PID no longer exists."

# --------------------------------------------------------------------------
section "4. RESOURCE LIMITS"

info "Current shell's resource limits:"
echo "  Max open files: $(ulimit -n)"
echo "  Max processes:  $(ulimit -u)"
echo "  Max file size:  $(ulimit -f)"

# --------------------------------------------------------------------------
section "5. /proc EXPLORATION"

TARGET_PID=1
info "Exploring PID $TARGET_PID via /proc:"

echo "  Command: $(cat /proc/$TARGET_PID/cmdline 2>/dev/null | tr '\0' ' ' || echo 'N/A')"
echo "  Status:"
grep -E "^(Name|State|Pid|PPid|Uid|VmRSS|Threads)" /proc/$TARGET_PID/status 2>/dev/null | sed 's/^/    /'

info "cgroup membership of current shell:"
cat /proc/$$/cgroup 2>/dev/null | head -5 | sed 's/^/  /'

# --------------------------------------------------------------------------
section "6. cgroup EXPLORATION"

if [ -d /sys/fs/cgroup ]; then
    info "cgroup v2 controllers:"
    cat /sys/fs/cgroup/cgroup.controllers 2>/dev/null | sed 's/^/  /'

    info "Current memory usage:"
    MEM=$(cat /sys/fs/cgroup/memory.current 2>/dev/null)
    if [ -n "$MEM" ]; then
        echo "  $(echo "scale=2; $MEM/1048576" | bc 2>/dev/null || echo "$MEM bytes") MB"
    else
        echo "  N/A (cgroup v2 may not be fully available)"
    fi
else
    echo "  cgroup filesystem not found at /sys/fs/cgroup"
fi

# --------------------------------------------------------------------------
section "7. SYSTEMD (if available)"

if command -v systemctl &>/dev/null; then
    info "Running services:"
    systemctl list-units --type=service --state=running --no-pager 2>/dev/null | head -10

    info "Failed services:"
    FAILED=$(systemctl list-units --type=service --state=failed --no-pager 2>/dev/null | grep -c "loaded" || echo "0")
    echo "  Failed services: $FAILED"
else
    echo "  systemd not available."
fi

# --------------------------------------------------------------------------
section "LAB COMPLETE"
echo "Key takeaways:"
echo "  1. fork()+exec() is how ALL processes are created"
echo "  2. SIGTERM = graceful, SIGKILL = force (last resort)"
echo "  3. cgroups control CPU/memory limits (K8s uses these!)"
echo "  4. /proc/PID/ gives you everything about a process"
echo "  5. systemd manages services (kubelet is a systemd service)"
