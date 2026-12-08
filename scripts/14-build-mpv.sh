#!/usr/bin/env bash
# Usage: ./14-build-mpv.sh ios|tvos|macos
# Builds static libmpv (LGPL) against PREFIX deps.
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=14-mpv
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

if [[ ! -d "$MPV_SRC" ]]; then
  echo "MPV_SRC not found: $MPV_SRC" >&2
  exit 1
fi

BUILD="$ROOT/build/mpv-$PLATFORM-$ARCH"
rm -rf "$BUILD"

COMMON_OPTS=(
  --native-file "$MESON_NATIVE"
  --cross-file "$MESON_CROSS"
  --prefix="$PREFIX"
  --libdir=lib
  --default-library=static
  --buildtype=release
  -Dgpl=false
  -Dlibmpv=true
  -Dcplayer=false
  -Dlua=disabled
  -Djavascript=disabled
  -Dzimg=disabled
  -Djpeg=disabled
  -Duchardet=disabled
  -Dlibarchive=disabled
  -Drubberband=disabled
  -Dlcms2=enabled
)

if [[ "${PLATFORM_FAMILY}" == "macos" ]]; then
  # bash 3.2 + set -u: empty "${arr[@]}" is unbound — branch instead of empty SWIFT_OPTS.
  MESON_EXTRA=()
  if [[ "$ARCH" == "x86_64" ]]; then
    # swiftc defaults to the host CPU; force Intel when cross-compiling.
    MESON_EXTRA+=(-Dswift-flags="-target x86_64-apple-macosx${MIN_VER}")
  fi
  # cocoa clipboard-mac.m needs generated osdep/mac/swift.h
  if [[ ${#MESON_EXTRA[@]} -gt 0 ]]; then
    meson setup "$BUILD" "$MPV_SRC" \
      "${COMMON_OPTS[@]}" \
      -Dswift-build=enabled \
      -Dcocoa=enabled \
      -Dcoreaudio=enabled \
      -Davfoundation=enabled \
      -Dvo-avfoundation=enabled \
      -Daudiounit=disabled \
      -Dgl=enabled \
      -Dgl-cocoa=enabled \
      -Dplain-gl=enabled \
      -Dios-gl=disabled \
      -Dvideotoolbox-gl=enabled \
      -Dvideotoolbox-pl=enabled \
      -Dvulkan=enabled \
      "${MESON_EXTRA[@]}"
  else
    meson setup "$BUILD" "$MPV_SRC" \
      "${COMMON_OPTS[@]}" \
      -Dswift-build=enabled \
      -Dcocoa=enabled \
      -Dcoreaudio=enabled \
      -Davfoundation=enabled \
      -Dvo-avfoundation=enabled \
      -Daudiounit=disabled \
      -Dgl=enabled \
      -Dgl-cocoa=enabled \
      -Dplain-gl=enabled \
      -Dios-gl=disabled \
      -Dvideotoolbox-gl=enabled \
      -Dvideotoolbox-pl=enabled \
      -Dvulkan=enabled
  fi
else
  # ios | tvos — AudioUnit AO + AVSampleBufferDisplayLayer VO (PiP / HDR path)
  meson setup "$BUILD" "$MPV_SRC" \
    "${COMMON_OPTS[@]}" \
    -Dswift-build=disabled \
    -Dcocoa=disabled \
    -Dcoreaudio=disabled \
    -Davfoundation=disabled \
    -Dvo-avfoundation=enabled \
    -Daudiounit=enabled \
    -Dgl=enabled \
    -Dgl-cocoa=disabled \
    -Dplain-gl=enabled \
    -Dios-gl=enabled \
    -Dvideotoolbox-gl=disabled \
    -Dvideotoolbox-pl=enabled \
    -Dvulkan=enabled
fi

meson compile -C "$BUILD" -j"$JOBS"
meson install -C "$BUILD"

# Apple ar cannot nest Swift's archive-shaped .o into libmpv.a; rebuild with libtool.
if [[ "${PLATFORM_FAMILY}" == "macos" ]]; then
  echo "==> relinking libmpv.a with libtool (Swift .o is an archive)"
  (
    cd "$BUILD"
    rm -f libmpv.a
    xcrun -sdk "$SDK" libtool -static -o libmpv.a osdep/mac/swift.o libmpv.a.p/*.o
    cp -f libmpv.a "$PREFIX/lib/libmpv.a"
  )
  if [[ ! -s "$PREFIX/lib/libmpv.a" ]] || [[ "$(wc -c <"$PREFIX/lib/libmpv.a")" -lt 100000 ]]; then
    echo "libmpv.a looks empty after libtool relink" >&2
    exit 1
  fi
  if ! lipo -info "$PREFIX/lib/libmpv.a" 2>/dev/null | grep -qw "$ARCH"; then
    echo "libmpv.a has no $ARCH slice after libtool relink" >&2
    lipo -info "$PREFIX/lib/libmpv.a" >&2 || true
    exit 1
  fi
  if lipo -info "$PREFIX/lib/libmpv.a" 2>/dev/null | grep -q 'Architectures in the fat file'; then
    echo "==> thinning libmpv.a to $ARCH"
    lipo -thin "$ARCH" "$PREFIX/lib/libmpv.a" -output "$PREFIX/lib/libmpv.a.thin"
    mv "$PREFIX/lib/libmpv.a.thin" "$PREFIX/lib/libmpv.a"
  fi
fi

# Upstream installs mpv.pc; verify / some consumers look for libmpv
if [[ -f "$PREFIX/lib/pkgconfig/mpv.pc" ]]; then
  ln -sfn mpv.pc "$PREFIX/lib/pkgconfig/libmpv.pc"
fi

mark_stamp "$STAMP"
echo "OK: libmpv -> $PREFIX/lib/libmpv.a"
echo "Headers: $PREFIX/include/mpv/"
