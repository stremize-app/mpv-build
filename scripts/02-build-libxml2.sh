#!/usr/bin/env bash
# Usage: ./02-build-libxml2.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=02-libxml2
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src libxml2)"
BUILD="$ROOT/build/libxml2-$PLATFORM-$ARCH"
rm -rf "$BUILD"

# Prefer meson when available in tree
if [[ -f "$SRC/meson.build" ]]; then
  meson setup "$BUILD" "$SRC" \
    --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
    --prefix="$PREFIX" \
    --libdir=lib \
    --default-library=static \
    --buildtype=release \
    -Dpython=false \
    -Diconv=enabled \
    -Dzlib=enabled \
    -Dhttp=false \
    -Dftp=false \
    -Dhistory=false \
    -Dreader=true \
    -Dwriter=true \
    -Dicu=disabled \
    -Dlzma=disabled
  meson compile -C "$BUILD" -j"$JOBS"
  meson install -C "$BUILD"
  # Meson .pc uses -I${includedir} plus SDK paths; FFmpeg + nested
  # #include <libxml/...> need the classic -I${includedir}/libxml2 only.
  cat >"$PREFIX/lib/pkgconfig/libxml-2.0.pc" <<EOF
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: libXML
Description: libXML library version2.
Version: 2.13.5
Libs: -L\${libdir} -lxml2 -lm -lz -liconv
Cflags: -I\${includedir}/libxml2
EOF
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
    --without-python \
    --without-lzma \
    --without-icu \
    --with-zlib \
    --with-iconv \
    CC="$CC" CFLAGS="$CFLAGS" LDFLAGS="$LDFLAGS"
  make -j"$JOBS"
  make install
fi

mark_stamp "$STAMP"
echo "OK: libxml2 -> $PREFIX"
