#!/usr/bin/env bash
# Usage: ./04-build-fribidi.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=04-fribidi
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src fribidi)"
BUILD="$ROOT/build/fribidi-$PLATFORM-$ARCH"
rm -rf "$BUILD"

meson setup "$BUILD" "$SRC" \
  --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
  --prefix="$PREFIX" \
  --libdir=lib \
  --default-library=static \
  --buildtype=release \
  -Ddocs=false \
  -Dbin=false \
  -Dtests=false

meson compile -C "$BUILD" -j"$JOBS"
meson install -C "$BUILD"

mark_stamp "$STAMP"
echo "OK: fribidi -> $PREFIX"
