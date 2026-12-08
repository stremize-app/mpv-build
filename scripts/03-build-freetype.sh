#!/usr/bin/env bash
# Usage: ./03-build-freetype.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=03-freetype
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src freetype)"
BUILD="$ROOT/build/freetype-$PLATFORM-$ARCH"
rm -rf "$BUILD"

meson setup "$BUILD" "$SRC" \
  --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
  --prefix="$PREFIX" \
  --libdir=lib \
  --default-library=static \
  --buildtype=release \
  -Dharfbuzz=disabled \
  -Dbrotli=disabled \
  -Dbzip2=disabled \
  -Dpng=disabled \
  -Dzlib=enabled \
  -Dtests=disabled

meson compile -C "$BUILD" -j"$JOBS"
meson install -C "$BUILD"

mark_stamp "$STAMP"
echo "OK: freetype -> $PREFIX"
