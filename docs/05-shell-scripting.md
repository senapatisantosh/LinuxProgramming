# Part 5: Shell Scripting & Automation

## Table of Contents
- [Bash Scripting Fundamentals](#bash-scripting-fundamentals)
- [Variables & Data Types](#variables--data-types)
- [Control Flow](#control-flow)
- [Functions](#functions)
- [Text Processing Pipeline](#text-processing-pipeline)
- [Regular Expressions](#regular-expressions)
- [Input/Output Redirection](#inputoutput-redirection)
- [Pipes — The Unix Philosophy](#pipes--the-unix-philosophy)
- [cron & Scheduled Tasks](#cron--scheduled-tasks)
- [Practical Scripts](#practical-scripts)
- [K8s Connection](#k8s-connection)

---

## Bash Scripting Fundamentals

### Script Structure

```bash
#!/bin/bash
# ^ Shebang: tells the kernel which interpreter to use

# Best practices: always start with these
set -euo pipefail
# -e  Exit on any error
# -u  Error on undefined variables
# -o pipefail  Pipe fails if any command in pipe fails

# Your script here
echo "Hello, DevOps!"
```

### Making Scripts Executable

```bash
# Method 1: chmod
chmod +x script.sh
./script.sh

# Method 2: explicit interpreter
bash script.sh

# Method 3: source (runs in CURRENT shell, shares variables)
source script.sh
. script.sh          # shorthand for source
```

---

## Variables & Data Types

```bash
# === Basic Variables ===
NAME="Linux"                    # No spaces around =
echo "Hello $NAME"              # Double quotes: variable expansion
echo 'Hello $NAME'              # Single quotes: literal (no expansion)
echo "Path is ${NAME}_files"    # Braces for clarity

# === Command Substitution ===
NOW=$(date +%Y-%m-%d)           # Modern syntax
FILES=$(ls /etc | wc -l)       # Store command output
echo "Date: $NOW, Files: $FILES"

# === Arithmetic ===
COUNT=5
NEXT=$((COUNT + 1))             # Arithmetic expansion
echo "$NEXT"                    # 6

# === Arrays ===
FRUITS=("apple" "banana" "cherry")
echo "${FRUITS[0]}"             # apple
echo "${FRUITS[@]}"             # all elements
echo "${#FRUITS[@]}"            # array length (3)

# Loop over array
for FRUIT in "${FRUITS[@]}"; do
    echo "I like $FRUIT"
done

# === Associative Arrays (bash 4+) ===
declare -A PORTS
PORTS[http]=80
PORTS[https]=443
PORTS[ssh]=22
echo "HTTP port: ${PORTS[http]}"

# === Special Variables ===
echo "$0"     # Script name
echo "$1"     # First argument
echo "$@"     # All arguments (as separate words)
echo "$#"     # Number of arguments
echo "$?"     # Last command's exit code
echo "$$"     # Current script PID
echo "$!"     # Last background process PID
```

### String Operations

```bash
STR="Hello, World!"

echo "${#STR}"              # Length: 13
echo "${STR:7}"             # Substring from 7: "World!"
echo "${STR:0:5}"           # Substring 0-5: "Hello"
echo "${STR/World/Linux}"   # Replace: "Hello, Linux!"
echo "${STR,,}"             # Lowercase: "hello, world!"
echo "${STR^^}"             # Uppercase: "HELLO, WORLD!"
echo "${STR%!}"             # Remove trailing: "Hello, World"
echo "${STR#Hello, }"       # Remove leading: "World!"

# Default values
echo "${UNDEFINED:-default}"     # Use default if unset
echo "${UNDEFINED:=default}"     # Set AND use default if unset
```

---

## Control Flow

### Conditionals

```bash
# === if/elif/else ===
if [ "$USER" = "root" ]; then
    echo "You are root"
elif [ "$USER" = "admin" ]; then
    echo "You are admin"
else
    echo "You are $USER"
fi

# === Test operators ===

# String comparison
[ "$a" = "$b" ]      # Equal
[ "$a" != "$b" ]     # Not equal
[ -z "$a" ]          # Empty string
[ -n "$a" ]          # Non-empty string

# Numeric comparison
[ "$a" -eq "$b" ]    # Equal
[ "$a" -ne "$b" ]    # Not equal
[ "$a" -gt "$b" ]    # Greater than
[ "$a" -lt "$b" ]    # Less than
[ "$a" -ge "$b" ]    # Greater or equal
[ "$a" -le "$b" ]    # Less or equal

# File tests
[ -f "$file" ]       # Is regular file
[ -d "$dir" ]        # Is directory
[ -e "$path" ]       # Exists
[ -r "$file" ]       # Is readable
[ -w "$file" ]       # Is writable
[ -x "$file" ]       # Is executable
[ -s "$file" ]       # File is non-empty
[ -L "$file" ]       # Is symbolic link

# Combine conditions
[ "$a" -gt 0 ] && [ "$a" -lt 100 ]  # AND
[ "$a" = "yes" ] || [ "$a" = "y" ]  # OR

# Modern test (preferred in bash scripts)
[[ "$str" =~ ^[0-9]+$ ]]    # Regex match
[[ "$str" == *.txt ]]        # Glob match
```

### Loops

```bash
# === for loop ===
for i in 1 2 3 4 5; do
    echo "Number: $i"
done

# C-style for
for ((i=0; i<10; i++)); do
    echo "Index: $i"
done

# Loop over files
for file in /etc/*.conf; do
    echo "Config: $file"
done

# Loop over command output
for pod in $(kubectl get pods -o name 2>/dev/null); do
    echo "Pod: $pod"
done

# === while loop ===
COUNT=0
while [ $COUNT -lt 5 ]; do
    echo "Count: $COUNT"
    COUNT=$((COUNT + 1))
done

# Read file line by line
while IFS= read -r line; do
    echo "Line: $line"
done < /etc/hosts

# Infinite loop with break
while true; do
    read -p "Continue? (y/n): " answer
    [ "$answer" = "n" ] && break
done

# === until loop ===
until [ -f /tmp/ready ]; do
    echo "Waiting for /tmp/ready..."
    sleep 1
done

# === case statement ===
case "$1" in
    start)
        echo "Starting..."
        ;;
    stop)
        echo "Stopping..."
        ;;
    restart)
        echo "Restarting..."
        ;;
    *)
        echo "Usage: $0 {start|stop|restart}"
        exit 1
        ;;
esac
```

---

## Functions

```bash
# Define a function
greet() {
    local name="$1"          # local variable
    local greeting="${2:-Hello}"  # default value
    echo "$greeting, $name!"
    return 0                 # exit code (0 = success)
}

# Call it
greet "World"                # "Hello, World!"
greet "Linux" "Welcome to"   # "Welcome to, Linux!"

# Check return value
if greet "DevOps"; then
    echo "Function succeeded"
fi

# Capture output
RESULT=$(greet "K8s")
echo "$RESULT"

# === Practical function: retry with backoff ===
retry() {
    local max_attempts=$1
    local delay=$2
    shift 2
    local cmd="$@"

    for ((i=1; i<=max_attempts; i++)); do
        echo "Attempt $i/$max_attempts: $cmd"
        if eval "$cmd"; then
            return 0
        fi
        if [ $i -lt $max_attempts ]; then
            echo "Failed. Retrying in ${delay}s..."
            sleep "$delay"
            delay=$((delay * 2))  # Exponential backoff
        fi
    done
    echo "All $max_attempts attempts failed."
    return 1
}

# Usage: retry 3 2 curl -s http://my-service/health
```

---

## Text Processing Pipeline

These are the power tools of Linux. Master these and you can process any data.

### grep — Search

```bash
# Basic search
grep "error" /var/log/syslog
grep -i "error" /var/log/syslog        # Case insensitive
grep -r "TODO" /src/                    # Recursive
grep -n "function" script.sh            # With line numbers
grep -c "ERROR" /var/log/app.log        # Count matches
grep -v "DEBUG" /var/log/app.log        # Invert (exclude)
grep -l "password" /etc/*               # Files containing match
grep -A 3 -B 1 "FATAL" /var/log/app.log  # Context (3 after, 1 before)
grep -E "error|warning|fatal" log.txt   # Extended regex (OR)
grep -P "\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}" log.txt  # Perl regex (IPs)
```

### sed — Stream Editor

```bash
# Replace (first occurrence per line)
sed 's/old/new/' file.txt

# Replace all occurrences
sed 's/old/new/g' file.txt

# In-place edit
sed -i 's/old/new/g' file.txt

# Delete lines
sed '/^#/d' config.txt              # Delete comments
sed '/^$/d' config.txt              # Delete empty lines
sed '1,5d' file.txt                 # Delete lines 1-5

# Insert/Append
sed '3i\New line here' file.txt     # Insert before line 3
sed '3a\New line here' file.txt     # Append after line 3

# Print specific lines
sed -n '10,20p' file.txt            # Print lines 10-20

# Multiple operations
sed -e 's/foo/bar/g' -e '/^$/d' file.txt
```

### awk — Pattern Processing

```bash
# Print specific columns
awk '{print $1, $3}' file.txt       # Columns 1 and 3

# With custom delimiter
awk -F: '{print $1, $3}' /etc/passwd  # user, UID

# Filter rows
awk '$3 > 1000' /etc/passwd          # UID > 1000
awk '/error/ {print $0}' log.txt     # Lines matching "error"

# Sum a column
awk '{sum += $5} END {print sum}' data.txt

# Format output
ps aux | awk '{printf "%-10s %5s %5s %s\n", $1, $3, $4, $11}'

# Practical: top memory consumers
ps aux --sort=-%mem | awk 'NR<=11 {printf "%-10s %6s %s\n", $1, $4, $11}'
```

### cut, sort, uniq, tr, wc

```bash
# cut — extract columns
cut -d: -f1,3 /etc/passwd           # Fields 1,3 with : delimiter
cut -c1-10 file.txt                 # Characters 1-10

# sort
sort file.txt                       # Alphabetical
sort -n file.txt                    # Numeric
sort -k2 -t: /etc/passwd            # Sort by field 2
sort -rn file.txt                   # Reverse numeric

# uniq (requires sorted input)
sort file.txt | uniq                # Remove duplicates
sort file.txt | uniq -c             # Count occurrences
sort file.txt | uniq -d             # Show only duplicates

# tr — translate characters
echo "HELLO" | tr 'A-Z' 'a-z'      # Lowercase
echo "hello world" | tr ' ' '\n'   # Replace spaces with newlines
echo "a::b::c" | tr -s ':'         # Squeeze repeated chars: "a:b:c"
cat file.txt | tr -d '\r'          # Remove Windows line endings!

# wc — word count
wc -l file.txt                     # Lines
wc -w file.txt                     # Words
wc -c file.txt                     # Bytes
```

---

## Regular Expressions

```
Pattern     Matches              Example
────────    ────────             ────────
.           Any single char      h.t → hat, hit, hot
*           Zero or more of prev ab* → a, ab, abb
+           One or more of prev  ab+ → ab, abb (not a)
?           Zero or one of prev  ab? → a, ab
^           Start of line        ^Error → lines starting with Error
$           End of line          ;$ → lines ending with ;
[abc]       Any of a, b, c       [Ee]rror → Error, error
[^abc]      Not a, b, or c       [^0-9] → non-digits
[a-z]       Range                [a-zA-Z] → any letter
\d          Any digit            \d{3} → 123
\w          Word character       \w+ → word
\s          Whitespace           \s+ → spaces/tabs
\b          Word boundary        \berror\b → "error" not "errors"
(abc)       Group                (ab)+ → ab, abab
a|b         Or                   error|warning
{n}         Exactly n times      \d{4} → 1234
{n,m}       n to m times         \d{2,4} → 12, 123, 1234
```

```bash
# Test regex
echo "192.168.1.100" | grep -P '^\d{1,3}(\.\d{1,3}){3}$'

# Extract IPs from log
grep -oP '\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}' /var/log/auth.log 2>/dev/null

# Validate email pattern
echo "user@example.com" | grep -P '^[\w.]+@[\w.]+\.\w+$'
```

---

## Input/Output Redirection

```bash
# === Standard Streams ===
# 0 = stdin (input)
# 1 = stdout (normal output)
# 2 = stderr (error output)

# Redirect stdout to file
ls /etc > output.txt               # Overwrite
ls /etc >> output.txt              # Append

# Redirect stderr to file
ls /nonexistent 2> errors.txt

# Redirect both stdout and stderr
ls /etc /nonexistent &> all.txt    # Both to same file
ls /etc /nonexistent > out.txt 2> err.txt  # Separate files

# Discard output
ls /etc > /dev/null                # Discard stdout
ls /etc 2>/dev/null                # Discard stderr
ls /etc &>/dev/null                # Discard everything

# Redirect stderr to stdout (combine)
ls /etc /nonexistent 2>&1 | grep "No"

# Here document (multi-line input)
cat <<EOF
Hello, $USER
Today is $(date)
EOF

# Here string
grep "root" <<< "root:x:0:0:root:/root:/bin/bash"

# Read from stdin
echo "Hello" | cat               # Pipe is stdin redirection

# Process substitution
diff <(ls /dir1) <(ls /dir2)     # Compare two command outputs
```

---

## Pipes — The Unix Philosophy

> "Do one thing well, and use pipes to compose."

```bash
# Basic pipe: output of left → input of right
cat /var/log/syslog | grep "error" | sort | uniq -c | sort -rn | head

# === Real-World Pipeline Examples ===

# Top 10 IPs hitting your server
cat /var/log/nginx/access.log | awk '{print $1}' | sort | uniq -c | sort -rn | head -10

# Disk usage by directory, sorted
du -sh /var/* 2>/dev/null | sort -rh | head -10

# Find largest open files
ls -lS /proc/*/fd/* 2>/dev/null | sort -k5 -rn | head

# Memory usage by process
ps aux --sort=-%mem | head -10

# Count HTTP status codes from log
awk '{print $9}' /var/log/nginx/access.log | sort | uniq -c | sort -rn

# Find all listening ports and their processes
ss -tlnp | awk 'NR>1 {print $4, $6}' | sort

# Pipeline with xargs
find /var/log -name "*.log" -mtime +30 | xargs ls -lh
echo "pod1 pod2 pod3" | xargs -n1 kubectl delete pod 2>/dev/null
```

### tee — Split Output

```bash
# Write to file AND display on screen
ls /etc | tee filelist.txt

# Append
ls /etc | tee -a filelist.txt

# Use in middle of pipeline
cat data.txt | sort | tee sorted.txt | head -5
```

---

## cron & Scheduled Tasks

### crontab Format

```
┌───────────── minute (0-59)
│ ┌───────────── hour (0-23)
│ │ ┌───────────── day of month (1-31)
│ │ │ ┌───────────── month (1-12)
│ │ │ │ ┌───────────── day of week (0-7, 0 and 7 = Sunday)
│ │ │ │ │
│ │ │ │ │
* * * * * command_to_execute
```

### Common Patterns

```bash
# Edit crontab
crontab -e

# List crontab
crontab -l

# Examples
* * * * *     /script.sh          # Every minute
*/5 * * * *   /script.sh          # Every 5 minutes
0 * * * *     /script.sh          # Every hour
0 0 * * *     /script.sh          # Daily at midnight
0 0 * * 0     /script.sh          # Weekly (Sunday midnight)
0 0 1 * *     /script.sh          # Monthly (1st of month)
30 2 * * 1-5  /script.sh          # Weekdays at 2:30 AM

# Always redirect output in cron
*/5 * * * * /opt/scripts/backup.sh >> /var/log/backup.log 2>&1

# System cron files
cat /etc/crontab            # System crontab
ls /etc/cron.d/             # Drop-in cron files
ls /etc/cron.daily/         # Daily scripts
ls /etc/cron.hourly/        # Hourly scripts
```

---

## Practical Scripts

### Health Check Script

```bash
#!/bin/bash
set -euo pipefail

# Health check for a service
SERVICE_URL="${1:-http://localhost:8080/health}"
MAX_RETRIES=5
RETRY_DELAY=2

for ((i=1; i<=MAX_RETRIES; i++)); do
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "$SERVICE_URL" || echo "000")

    if [ "$HTTP_CODE" = "200" ]; then
        echo "OK: Service is healthy (HTTP $HTTP_CODE)"
        exit 0
    fi

    echo "WARN: Attempt $i/$MAX_RETRIES - HTTP $HTTP_CODE"
    [ $i -lt $MAX_RETRIES ] && sleep $RETRY_DELAY
done

echo "CRITICAL: Service is unhealthy after $MAX_RETRIES attempts"
exit 1
```

### Log Analyzer Script

```bash
#!/bin/bash
set -euo pipefail

LOG_FILE="${1:-/var/log/syslog}"

echo "=== Log Analysis: $LOG_FILE ==="
echo ""

echo "--- Error Count by Type ---"
grep -i "error\|warn\|crit\|fatal" "$LOG_FILE" 2>/dev/null \
    | awk '{for(i=1;i<=NF;i++) if(tolower($i)~/error|warn|crit|fatal/) print tolower($i)}' \
    | sort | uniq -c | sort -rn

echo ""
echo "--- Top 10 Log Sources ---"
awk '{print $5}' "$LOG_FILE" 2>/dev/null | cut -d: -f1 | sort | uniq -c | sort -rn | head -10

echo ""
echo "--- Errors per Hour ---"
grep -i "error" "$LOG_FILE" 2>/dev/null \
    | awk '{print $3}' | cut -d: -f1 | sort | uniq -c
```

### Deployment Script Template

```bash
#!/bin/bash
set -euo pipefail

APP_NAME="${1:?Usage: $0 <app-name> <version>}"
VERSION="${2:?Usage: $0 <app-name> <version>}"
NAMESPACE="${NAMESPACE:-default}"

echo "Deploying $APP_NAME:$VERSION to namespace $NAMESPACE"

# Pre-flight checks
echo "--- Pre-flight checks ---"
command -v kubectl >/dev/null || { echo "kubectl not found"; exit 1; }
kubectl cluster-info >/dev/null || { echo "Cannot reach cluster"; exit 1; }

# Update image
echo "--- Updating deployment ---"
kubectl set image "deployment/$APP_NAME" \
    "$APP_NAME=$APP_NAME:$VERSION" \
    -n "$NAMESPACE"

# Wait for rollout
echo "--- Waiting for rollout ---"
if kubectl rollout status "deployment/$APP_NAME" -n "$NAMESPACE" --timeout=300s; then
    echo "SUCCESS: $APP_NAME:$VERSION deployed"
else
    echo "FAILED: Rolling back..."
    kubectl rollout undo "deployment/$APP_NAME" -n "$NAMESPACE"
    exit 1
fi
```

---

## K8s Connection

| Linux Concept | K8s Equivalent | Example |
|---------------|----------------|---------|
| Bash script | Init container | Run setup before main container |
| cron job | CronJob | `schedule: "*/5 * * * *"` |
| Environment variables | `env:` in Pod spec | `env: [{name: DB_HOST, value: ...}]` |
| Config files | ConfigMap | Mount config as files or env vars |
| Secrets in files | Secret | Mounted as files or env vars |
| stdin/stdout/stderr | Container logs | `kubectl logs pod-name` |
| Pipes | Sidecar pattern | Log shipper sidecar |
| Health check script | Liveness/Readiness probes | `livenessProbe: exec: command: [...]` |
| `grep /var/log` | `kubectl logs --grep` | Search pod logs |

### K8s CronJob Example

```yaml
# Linux: */5 * * * * /opt/scripts/cleanup.sh
# K8s equivalent:
apiVersion: batch/v1
kind: CronJob
metadata:
  name: cleanup
spec:
  schedule: "*/5 * * * *"    # Same cron syntax!
  jobTemplate:
    spec:
      template:
        spec:
          containers:
          - name: cleanup
            image: busybox
            command: ["/bin/sh", "-c"]
            args:
            - |
              echo "Running cleanup at $(date)"
              find /data -mtime +7 -delete
              echo "Done"
          restartPolicy: OnFailure
```

### K8s Probes (Health Checks)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: app
spec:
  containers:
  - name: app
    image: myapp
    # Exec probe — runs a shell command (like our health check script)
    livenessProbe:
      exec:
        command:
        - /bin/sh
        - -c
        - curl -f http://localhost:8080/health || exit 1
      initialDelaySeconds: 10
      periodSeconds: 5

    # HTTP probe
    readinessProbe:
      httpGet:
        path: /ready
        port: 8080
      initialDelaySeconds: 5
      periodSeconds: 3
```

---

**Previous**: [← Part 4 - Networking](04-networking.md) | **Next**: [Part 6 - Containers & Linux Internals →](06-containers-internals.md)
