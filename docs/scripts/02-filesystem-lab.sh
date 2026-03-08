#!/bin/bash
#==============================================================================
# Lab 2: File System & Permissions
#==============================================================================

set -e

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

section() { echo -e "\n${GREEN}══ $1 ══${NC}\n"; }
info() { echo -e "${CYAN}► $1${NC}"; }
warn() { echo -e "${YELLOW}  ⚠ $1${NC}"; }

LAB_DIR="/tmp/fs-lab-$$"
mkdir -p "$LAB_DIR"
cd "$LAB_DIR"

# --------------------------------------------------------------------------
section "1. FILE TYPES"

info "Creating different file types:"
touch regular_file.txt
mkdir directory
ln -s regular_file.txt symlink
mkfifo named_pipe

ls -la
echo ""
info "File type detection:"
file regular_file.txt
file directory
file symlink
file named_pipe

# --------------------------------------------------------------------------
section "2. INODES"

echo "hello" > file_a.txt
info "File A inode:"
ls -i file_a.txt

info "Creating hard link:"
ln file_a.txt file_b.txt
ls -li file_a.txt file_b.txt
echo "  ^ Same inode number! Both point to same data."

info "Creating symbolic link:"
ln -s file_a.txt file_c.txt
ls -li file_a.txt file_c.txt
echo "  ^ Different inode numbers."

info "Modifying through hard link:"
echo "modified" > file_b.txt
echo "  file_a.txt now says: $(cat file_a.txt)"
echo "  Both names point to the same data."

# --------------------------------------------------------------------------
section "3. PERMISSIONS"

touch testfile
info "Default permissions:"
ls -la testfile

info "Setting 755 (rwxr-xr-x):"
chmod 755 testfile
ls -la testfile

info "Setting 600 (rw-------):"
chmod 600 testfile
ls -la testfile

info "Using symbolic mode (u+x, g+r):"
chmod u+x,g+r testfile
ls -la testfile

# --------------------------------------------------------------------------
section "4. DIRECTORY PERMISSIONS"

mkdir testdir
echo "secret" > testdir/secret.txt

info "Removing execute from directory:"
chmod 644 testdir
echo "  Try to cd into testdir:"
cd "$LAB_DIR/testdir" 2>&1 || echo "  Permission denied! (need x on directory)"

info "Restoring execute:"
chmod 755 testdir
cd "$LAB_DIR/testdir" && echo "  Success! Can enter directory now."
cd "$LAB_DIR"

# --------------------------------------------------------------------------
section "5. VIRTUAL FILESYSTEMS"

info "Process info from /proc:"
echo "  PID 1 command: $(cat /proc/1/cmdline 2>/dev/null | tr '\0' ' ' || echo 'N/A')"
echo "  Open files system-wide: $(cat /proc/sys/fs/file-nr 2>/dev/null || echo 'N/A')"
echo "  IP forwarding: $(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null || echo 'N/A')"

info "Mounted filesystems:"
mount | head -5
echo "  ... ($(mount | wc -l) total mounts)"

# --------------------------------------------------------------------------
section "6. DISK USAGE"

info "Disk usage of key directories:"
du -sh /var/log 2>/dev/null || echo "  /var/log: N/A"
du -sh /tmp 2>/dev/null || echo "  /tmp: N/A"

info "Filesystem usage:"
df -h / 2>/dev/null | head -5

# --------------------------------------------------------------------------
section "CLEANUP"
rm -rf "$LAB_DIR"
echo "Lab complete! Temporary files cleaned up."
echo ""
echo "Key takeaways:"
echo "  1. Everything in Linux is a file (even devices and processes)"
echo "  2. Inodes are the real identity, filenames are just labels"
echo "  3. Directory 'x' permission means 'enter', not 'execute'"
echo "  4. /proc and /sys are virtual - kernel generates them on the fly"
echo "  5. K8s SecurityContext maps directly to Linux permissions"
