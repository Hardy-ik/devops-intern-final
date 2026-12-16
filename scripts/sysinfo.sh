#!/usr/bin/env bash
# sysinfo.sh - report the host environment for the NGINX deployment.
set -euo pipefail

echo "== Host information =="
echo "User:            $(id -un)"
echo "Effective UID:   $(id -u)"
echo "Hostname:        $(hostname)"
echo "Kernel release:  $(uname -r)"
echo "Date (ISO-8601): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo

echo "== Disk usage =="
df -h
echo

echo "== Memory usage =="
if command -v free >/dev/null 2>&1; then
    free -h
elif [ -r /proc/meminfo ]; then
    awk '/^MemTotal:|^MemFree:|^MemAvailable:/ { printf "%-14s %s %s\n", $1, $2, $3 }' /proc/meminfo
else
    echo "Memory information is not available on this host."
fi
echo

echo "== Docker daemon =="
if ! command -v docker >/dev/null 2>&1; then
    echo "Docker CLI is not installed."
elif docker info >/dev/null 2>&1; then
    echo "Docker daemon: running (server $(docker info --format '{{.ServerVersion}}'))"
else
    echo "Docker daemon: not reachable"
fi
