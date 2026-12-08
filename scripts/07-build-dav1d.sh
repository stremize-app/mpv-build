#!/usr/bin/env bash
# Usage: ./07-build-dav1d.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=07-dav1d
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src dav1d)"
BUILD="$ROOT/build/dav1d-$PLATFORM-$ARCH"
rm -rf "$BUILD"

meson setup "$BUILD" "$SRC" \
  --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
  --prefix="$PREFIX" \
  --libdir=lib \
  --default-library=static \
  --buildtype=release \
  -Denable_tools=false \
  -Denable_examples=false \
  -Denable_tests=false \
  -Denable_docs=false

meson compile -C "$BUILD" -j"$JOBS"
meson install -C "$BUILD"

mark_stamp "$STAMP"
echo "OK: dav1d -> $PREFIX"
