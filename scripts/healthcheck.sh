#!/usr/bin/env bash
# healthcheck.sh - verify the running application answers with HTTP 200.
# Usage: healthcheck.sh [URL]   (default: http://localhost:8080)
set -euo pipefail

TARGET_URL="${1:-http://localhost:8080}"

if ! command -v curl >/dev/null 2>&1; then
    echo "FAIL: curl is required to run the health check." >&2
    exit 2
fi

# curl prints the HTTP status code. A connection error makes curl exit non-zero.
if ! STATUS_CODE="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 "$TARGET_URL")"; then
    echo "FAIL: could not reach $TARGET_URL (connection error)." >&2
    exit 1
fi

if [ "$STATUS_CODE" = "200" ]; then
    echo "OK: $TARGET_URL returned HTTP $STATUS_CODE."
    exit 0
fi

echo "FAIL: $TARGET_URL returned HTTP $STATUS_CODE (expected 200)." >&2
exit 1
