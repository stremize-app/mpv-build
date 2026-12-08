#!/usr/bin/env bash
# Usage: ./12-build-libplacebo.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=12-libplacebo
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src libplacebo)"
BUILD="$ROOT/build/libplacebo-$PLATFORM-$ARCH"
rm -rf "$BUILD"

DOVI_OPTS=(-Ddovi=disabled -Dlibdovi=disabled)
if [[ -f "$PREFIX/lib/pkgconfig/dovi.pc" || -f "$PREFIX/lib/pkgconfig/libdovi.pc" ]]; then
  DOVI_OPTS=(-Ddovi=enabled -Dlibdovi=enabled)
fi

# libplacebo needs vulkan headers (from MoltenVK step) + shaderc + lcms2 (+ optional libdovi)
meson setup "$BUILD" "$SRC" \
  --native-file "$MESON_NATIVE" \
  --cross-file "$MESON_CROSS" \
  --prefix="$PREFIX" \
  --libdir=lib \
  --default-library=static \
  --buildtype=release \
  -Ddemos=false \
  -Dtests=false \
  -Dvulkan=enabled \
  -Dvk-proc-addr=enabled \
  -Dglslang=disabled \
  -Dshaderc=enabled \
  -Dlcms=enabled \
  "${DOVI_OPTS[@]}" \
  -Dopengl=disabled \
  -Dxxhash=disabled \
  -Dunwind=disabled

meson compile -C "$BUILD" -j"$JOBS"
meson install -C "$BUILD"

mark_stamp "$STAMP"
echo "OK: libplacebo -> $PREFIX"
