#!/usr/bin/env bash
#
# system_health.sh - Basic system health monitor
#
# Checks CPU, memory and disk usage against warning thresholds,
# shows the top 5 processes by CPU, and prints OK or WARNING per check.
#
# Usage: ./scripts/system_health.sh
# Thresholds can be overridden via environment variables:
#   CPU_THRESHOLD, MEM_THRESHOLD, DISK_THRESHOLD (percent, default 80)

# ---------------- Configuration (editable) ----------------
CPU_THRESHOLD="${CPU_THRESHOLD:-80}"    # warn if CPU usage % exceeds this
MEM_THRESHOLD="${MEM_THRESHOLD:-80}"    # warn if memory usage % exceeds this
DISK_THRESHOLD="${DISK_THRESHOLD:-80}"  # warn if disk usage % exceeds this

# ---------------- Helper functions ----------------

# Print the result of one check: OK or WARNING
report() {
    local name="$1"   # what we checked
    local value="$2"  # current value in percent
    local limit="$3"  # warning threshold in percent

    # Compare as integers (values are truncated to whole percent)
    if [ "${value%.*}" -gt "$limit" ]; then
        printf "%-12s WARNING: %s%% (threshold %s%%)\n" "$name" "$value" "$limit"
        return 1
    else
        printf "%-12s OK: %s%% (threshold %s%%)\n" "$name" "$value" "$limit"
        return 0
    fi
}

# ---------------- Check required commands ----------------
# The script needs: awk, df, free, ps. (top is optional.)
REQUIRED_COMMANDS="awk df free ps"
MISSING=0
for cmd in $REQUIRED_COMMANDS; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: required command '$cmd' is not installed or not in PATH." >&2
        MISSING=1
    fi
done
if [ "$MISSING" -ne 0 ]; then
    echo "Please install the missing commands and run this script again." >&2
    exit 1
fi

# ---------------- CPU usage ----------------
# Use a 1-second sample of /proc/stat (works everywhere, no extra tools):
read -r _ cpu_user cpu_nice cpu_sys cpu_idle _ < /proc/stat
sleep 1
read -r _ cpu_user2 cpu_nice2 cpu_sys2 cpu_idle2 _ < /proc/stat
# Totals before and after the sample
t1=$((cpu_user + cpu_nice + cpu_sys + cpu_idle))
t2=$((cpu_user2 + cpu_nice2 + cpu_sys2 + cpu_idle2))
# Percent of time spent busy (non-idle) during the window
cpu_usage=$(( 100 * (t2 - cpu_idle2 - (t1 - cpu_idle)) / (t2 - t1) ))

# ---------------- Memory usage ----------------
# free: total minus available, as a percent of total
mem_usage=$(free | awk '/Mem:/ {printf "%.1f", ($2 - $7) / $2 * 100}')

# ---------------- Disk usage ----------------
# df: percent used of the root filesystem
disk_usage=$(df / | awk 'NR==2 {gsub("%", ""); print $5}')

# ---------------- Report ----------------
echo "=== System Health Report: $(hostname) ($(date)) ==="
echo "Thresholds: CPU ${CPU_THRESHOLD}% | MEM ${MEM_THRESHOLD}% | DISK ${DISK_THRESHOLD}%"
echo ""

WARN=0
report "CPU" "$cpu_usage" "$CPU_THRESHOLD" || WARN=1
report "Memory" "$mem_usage" "$MEM_THRESHOLD" || WARN=1
report "Disk" "$disk_usage" "$DISK_THRESHOLD" || WARN=1

# ---------------- Top 5 processes by CPU ----------------
echo ""
echo "Top 5 processes by CPU usage:"
ps -eo pid,comm,%cpu --sort=-%cpu | head -6

echo ""
if [ "$WARN" -ne 0 ]; then
    echo "Overall status: WARNING - one or more thresholds exceeded."
    exit 2
else
    echo "Overall status: OK - all resources within thresholds."
fi
