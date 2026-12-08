#!/usr/bin/env bash
# Usage: ./06-build-libass.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=06-libass
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src libass)"
BUILD="$ROOT/build/libass-$PLATFORM-$ARCH"
rm -rf "$BUILD"

# libass uses autotools primarily; meson may exist on newer tags.
ASS_CORETEXT=enabled
ASS_REQUIRE_FONT=true
if [[ "$PLATFORM" == "tvos" ]]; then
  # CoreText font path incomplete on tvOS; allow build without system provider
  ASS_CORETEXT=disabled
  ASS_REQUIRE_FONT=false
fi

if [[ -f "$SRC/meson.build" ]]; then
  meson setup "$BUILD" "$SRC" \
    --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
    --prefix="$PREFIX" \
    --libdir=lib \
    --default-library=static \
    --buildtype=release \
    -Dfontconfig=disabled \
    -Dasm=disabled \
    -Dcoretext="$ASS_CORETEXT" \
    -Drequire-system-font-provider="$ASS_REQUIRE_FONT" \
    -Dtest=false \
    -Dprofile=false
  meson compile -C "$BUILD" -j"$JOBS"
  meson install -C "$BUILD"
else
  (
    cd "$SRC"
    if [[ ! -f configure ]]; then
      ./autogen.sh
    fi
  )
  mkdir -p "$BUILD"
  cd "$BUILD"
  "$SRC/configure" \
    --prefix="$PREFIX" \
    --host="$HOST_TRIPLE" \
    --enable-static \
    --disable-shared \
    --disable-require-system-font-provider \
    --disable-fontconfig \
    --enable-coretext \
    CC="$CC" CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS" \
    PKG_CONFIG_PATH="$PKG_CONFIG_PATH"
  make -j"$JOBS"
  make install
fi

mark_stamp "$STAMP"
echo "OK: libass -> $PREFIX"
