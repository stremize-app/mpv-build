#!/usr/bin/env bash
# Usage: ./13-build-ffmpeg.sh ios|tvos|macos
# LGPL FFmpeg with VideoToolbox + libdav1d + openssl + libxml2
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=13-ffmpeg
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$FFMPEG_SRC"
if [[ ! -d "$SRC" ]]; then
  echo "FFMPEG_SRC not found: $SRC" >&2
  exit 1
fi
echo "building ffmpeg from $SRC"
BUILD="$ROOT/build/ffmpeg-$PLATFORM-$ARCH"
rm -rf "$BUILD"
mkdir -p "$BUILD"

# Patches are expected to already live in FFMPEG_SRC; keep idempotent
# appliers so an unpatched tree still builds correctly.
apply_vt_metal_patch() {
  local f="$SRC/libavcodec/videotoolbox.c"
  if grep -q 'kCVPixelBufferMetalCompatibilityKey' "$f"; then
    echo "videotoolbox Metal patch already applied"
    return 0
  fi
  local patch="$ROOT/patches/ffmpeg-videotoolbox-metal.patch"
  if patch -d "$SRC" -p1 --dry-run -i "$patch" >/dev/null 2>&1; then
    patch -d "$SRC" -p1 -i "$patch"
  else
    echo "unified patch miss — applying sed fallback"
    sed -i.bak \
      -e 's/kCVPixelBufferOpenGLESCompatibilityKey/kCVPixelBufferMetalCompatibilityKey/g' \
      -e 's/kCVPixelBufferIOSurfaceOpenGLTextureCompatibilityKey/kCVPixelBufferMetalCompatibilityKey/g' \
      "$f"
    rm -f "$f.bak"
  fi
}
apply_vt_metal_patch

# Dolby Vision: dvh1 + dvcC/dvvC + RPU passthrough (idempotent)
apply_vt_dovi_patch() {
  local f="$SRC/libavcodec/videotoolbox.c"
  local hevc="$SRC/libavcodec/hevc/hevcdec.c"
  if grep -q 'videotoolbox_dvcc_extradata_create' "$f" \
     && grep -q 'videotoolbox"))' "$hevc"; then
    echo "videotoolbox Dolby Vision patch already applied"
    return 0
  fi
  local patch="$ROOT/patches/ffmpeg-videotoolbox-dolby-vision.patch"
  if [[ ! -f "$patch" ]]; then
    echo "WARN: missing $patch" >&2
    return 0
  fi
  if patch -d "$SRC" -p1 --dry-run -i "$patch" >/dev/null 2>&1; then
    patch -d "$SRC" -p1 -i "$patch"
    echo "applied videotoolbox Dolby Vision patch"
  else
    echo "ERROR: failed to apply $patch (expected changes already in FFMPEG_SRC)" >&2
    return 1
  fi
}
apply_vt_dovi_patch

# libxml2 classic pkg-config uses -I.../libxml2; FFmpeg's default check
# header path (libxml2/libxml/...) does not match. Align the check.
if grep -q 'libxml2/libxml/xmlversion.h xmlCheckVersion' "$SRC/configure"; then
  sed -i.bak \
    's|require_pkg_config libxml2 libxml-2.0 libxml2/libxml/xmlversion.h xmlCheckVersion|require_pkg_config libxml2 libxml-2.0 libxml/xmlversion.h xmlCheckVersion|' \
    "$SRC/configure"
  rm -f "$SRC/configure.bak"
fi

# Ensure libxml-2.0.pc has classic Cflags (may already be fixed by 02 script)
if [[ -f "$PREFIX/lib/pkgconfig/libxml-2.0.pc" ]] \
  && ! grep -q 'includedir}/libxml2' "$PREFIX/lib/pkgconfig/libxml-2.0.pc"; then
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
fi

# Provide a minimal zlib.pc from the SDK so FFmpeg pkg-config checks succeed
if [[ ! -f "$PREFIX/lib/pkgconfig/zlib.pc" ]]; then
  cat >"$PREFIX/lib/pkgconfig/zlib.pc" <<EOF
prefix=$SDKROOT/usr
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: zlib
Description: zlib compression library
Version: 1.2.11
Libs: -lz
Cflags: -I\${includedir}
EOF
fi

cd "$BUILD"

# gas-preprocessor not required for arm64 clang
CONFIGURE=(
  "$SRC/configure"
  --prefix="$PREFIX"
  --enable-cross-compile
  --target-os=darwin
  --arch="$ARCH"
  --cc="$CC"
  --cxx="$CXX"
  --ar="$AR"
  --ranlib="$RANLIB"
  --strip="$STRIP"
  --nm="$NM"
  --sysroot="$SDKROOT"
  --pkg-config="$PKG_CONFIG"
  --enable-static
  --disable-shared
  --enable-pic
  --enable-version3
  --disable-gpl
  --disable-nonfree
  --disable-programs
  --disable-doc
  --disable-debug
  --disable-autodetect
  --enable-zlib
  --enable-avcodec
  --enable-avformat
  --enable-avutil
  --enable-swscale
  --enable-swresample
  --enable-avfilter
  --enable-network
  --enable-videotoolbox
  --enable-libdav1d
  --enable-openssl
  --enable-libxml2
  --enable-protocol=file,http,https,tls,tcp,udp,rtp,rtmp,hls,crypto
  --disable-xlib
  --disable-vaapi
  --disable-vdpau
  --disable-alsa
  --disable-libxcb
  --disable-libdrm
  --extra-cflags="$CFLAGS"
  --extra-ldflags="$LDFLAGS"
)

# AudioToolbox helps macOS downmix; on iOS the avdevice AT backend uses
# macOS-only CoreAudio AudioObject APIs and fails to compile.
if [[ "${PLATFORM_FAMILY}" == "macos" ]]; then
  CONFIGURE+=(--enable-audiotoolbox)
else
  CONFIGURE+=(--disable-audiotoolbox)
fi

"${CONFIGURE[@]}"

# libswscale aarch64 host codegen (ops_static) is built with HOSTCC/clang.
# env.sh exports SDKROOT for the *target* SDK (iphoneos/appletvos); clang
# honors SDKROOT and then produces a host binary that cannot run (SIGKILL).
# Force the macOS SDK for all HOSTCC/HOSTLD invocations.
MACOS_SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
HOST_FORCE=(
  "HOSTCFLAGS=-isysroot ${MACOS_SDKROOT} -std=c17 -Wall -O3"
  "HOSTLDFLAGS=-isysroot ${MACOS_SDKROOT}"
)
if [[ "$ARCH" == "arm64" && -f "$SRC/libswscale/aarch64/ops_static.c" ]]; then
  make "${HOST_FORCE[@]}" libswscale/aarch64/ops_static
fi

make "${HOST_FORCE[@]}" -j"$JOBS"
make install

mark_stamp "$STAMP"
echo "OK: ffmpeg -> $PREFIX"
