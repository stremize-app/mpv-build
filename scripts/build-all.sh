#!/usr/bin/env bash
# Usage: ./build-all.sh ios|tvos|macos|macos-intel
# Runs 01→14 in order. Stamps in PREFIX skip completed steps (FORCE=1 to rebuild all).
set -euo pipefail
cd "$(dirname "$0")"

PLATFORM="${1:?usage: $0 ios|tvos|macos|macos-intel}"

if [[ "${FORCE:-0}" == "1" ]]; then
  # shellcheck source=env.sh
  source "./env.sh" "$PLATFORM"
  echo "FORCE=1 — clearing stamps in $PREFIX"
  rm -f "$PREFIX"/.stamp-*
fi

STEPS=(
  01-build-openssl.sh
  02-build-libxml2.sh
  03-build-freetype.sh
  04-build-fribidi.sh
  05-build-harfbuzz.sh
  06-build-libass.sh
  07-build-dav1d.sh
  08-build-libdovi.sh
  09-build-lcms2.sh
  10-build-shaderc.sh
  11-build-moltenvk.sh
  12-build-libplacebo.sh
  13-build-ffmpeg.sh
  14-build-mpv.sh
)

echo "=== build-all $PLATFORM ==="
for step in "${STEPS[@]}"; do
  echo
  echo "---------- $step $PLATFORM ----------"
  "./$step" "$PLATFORM"
done

echo
echo "=== done $PLATFORM ==="
echo "After ios+tvos+macos: ./15-package-xcframework.sh"
