#!/usr/bin/env bash
# Usage: ./05-build-harfbuzz.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=05-harfbuzz
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src harfbuzz)"
BUILD="$ROOT/build/harfbuzz-$PLATFORM-$ARCH"
rm -rf "$BUILD"

CORETEXT=enabled
if [[ "$PLATFORM" == "tvos" ]]; then
  # kCTFontDefaultOrientation (and related) unavailable on tvOS SDK
  CORETEXT=disabled
fi

meson setup "$BUILD" "$SRC" \
  --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
  --prefix="$PREFIX" \
  --libdir=lib \
  --default-library=static \
  --buildtype=release \
  -Dtests=disabled \
  -Ddocs=disabled \
  -Dutilities=disabled \
  -Dglib=disabled \
  -Dgobject=disabled \
  -Dcairo=disabled \
  -Dchafa=disabled \
  -Dicu=disabled \
  -Dfreetype=enabled \
  -Dcoretext="$CORETEXT"

meson compile -C "$BUILD" -j"$JOBS"
meson install -C "$BUILD"

mark_stamp "$STAMP"
echo "OK: harfbuzz -> $PREFIX"
