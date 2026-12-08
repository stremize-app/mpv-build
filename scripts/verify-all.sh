#!/usr/bin/env bash
# Usage: ./verify-all.sh
# Runs verify.sh for ios, tvos, and macos (decode smoke only on macos).
set -euo pipefail
cd "$(dirname "$0")"

PLATFORMS=(ios tvos macos)
FAILED=0

for p in "${PLATFORMS[@]}"; do
  echo
  echo "############################################"
  echo "# verify $p"
  echo "############################################"
  if ! ./verify.sh "$p"; then
    FAILED=1
  fi
done

echo
if [[ "$FAILED" -ne 0 ]]; then
  echo "=== verify-all: FAILED ===" >&2
  exit 1
fi
echo "=== verify-all: OK ==="
exit 0
