#!/usr/bin/env bash
# Usage: ./09-build-lcms2.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=09-lcms2
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src lcms2)"
BUILD="$ROOT/build/lcms2-$PLATFORM-$ARCH"
rm -rf "$BUILD"
mkdir -p "$BUILD"

if [[ -f "$SRC/meson.build" ]]; then
  meson setup "$BUILD" "$SRC" \
    --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
    --prefix="$PREFIX" \
    --libdir=lib \
    --default-library=static \
    --buildtype=release \
    -Dutils=false \
    -Djpeg=disabled \
    -Dtiff=disabled
  meson compile -C "$BUILD" -j"$JOBS"
  meson install -C "$BUILD"
else
  (
    cd "$SRC"
    if [[ ! -f configure ]]; then
      ./autogen.sh
    fi
  )
  cd "$BUILD"
  "$SRC/configure" \
    --prefix="$PREFIX" \
    --host="$HOST_TRIPLE" \
    --enable-static \
    --disable-shared \
    --without-jpeg \
    --without-tiff \
    --without-zlib \
    CC="$CC" CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS"
  make -j"$JOBS"
  make install
fi

mark_stamp "$STAMP"
echo "OK: lcms2 -> $PREFIX"
