#!/usr/bin/env bash
#
# application_health.sh - Check whether a web application is up
#
# Usage: ./scripts/application_health.sh <URL>
# Optional: TIMEOUT (seconds, default 10) via environment variable.
#
# Prints the URL, HTTP status code and UP/DOWN status.
# Exit codes: 0 = UP, 1 = DOWN, 2 = usage/curl error.

# ---------------- Configuration ----------------
TIMEOUT="${TIMEOUT:-10}"   # seconds to wait for a response

# ---------------- Check that curl is available ----------------
if ! command -v curl >/dev/null 2>&1; then
    echo "ERROR: curl is not installed or not in PATH. Please install curl." >&2
    exit 2
fi

# ---------------- Validate arguments ----------------
if [ $# -ne 1 ]; then
    echo "Usage: $0 <URL>" >&2
    echo "Example: $0 http://localhost:4499/" >&2
    exit 2
fi
URL="$1"

# ---------------- Perform the check ----------------
# -s  : silent (no progress bar)
# -o  : discard the body, we only need the status code
# -w  : write the HTTP status code to stdout
# --max-time : give up after TIMEOUT seconds
# Executed in a subshell so failures can't kill the script.
http_code=$(curl -s -o /dev/null -w "%{http_code}" --max-time "$TIMEOUT" "$URL")
curl_exit=$?

# ---------------- Decide status ----------------
if [ $curl_exit -eq 0 ] && [ "$http_code" -ge 200 ] 2>/dev/null && [ "$http_code" -le 299 ] 2>/dev/null; then
    STATUS="UP"
    result=0
elif [ $curl_exit -ne 0 ] || [ "$http_code" = "000" ]; then
    # curl failed to connect, timed out, or got no HTTP response
    STATUS="DOWN"
    http_code="N/A (no response)"
    result=1
else
    # Got an HTTP response, but status is outside 200-299
    STATUS="DOWN"
    result=1
fi

# ---------------- Report ----------------
echo "URL:            $URL"
echo "Timeout:        ${TIMEOUT}s"
echo "HTTP status:    $http_code"
echo "Health status:  $STATUS"

exit $result
