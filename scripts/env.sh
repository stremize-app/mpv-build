#!/usr/bin/env bash
# Usage: source ./env.sh ios|tvos|macos|macos-intel
# Shared SDK / toolchain / PREFIX for every build-*.sh script.
set -euo pipefail

PLATFORM="${1:?usage: source env.sh ios|tvos|macos|macos-intel}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
MPV_SRC="${MPV_SRC:-$ROOT/mpv}"
FFMPEG_SRC="${FFMPEG_SRC:-$ROOT/FFmpeg}"
SRC_DIR="${SRC_DIR:-$ROOT/src}"
DIST="$ROOT/dist"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"

case "$PLATFORM" in
  ios)
    SDK=iphoneos
    ARCH=arm64
    MIN_VER=15.0
    MIN_FLAG="-miphoneos-version-min=${MIN_VER}"
    MESON_CROSS="$ROOT/cross/ios-arm64.ini"
    HOST_TRIPLE=aarch64-apple-darwin
    OPENSSL_TARGET=ios64-xcrun
    ;;
  tvos)
    SDK=appletvos
    ARCH=arm64
    MIN_VER=15.0
    MIN_FLAG="-mappletvos-version-min=${MIN_VER}"
    MESON_CROSS="$ROOT/cross/tvos-arm64.ini"
    HOST_TRIPLE=aarch64-apple-darwin
    OPENSSL_TARGET=ios64-xcrun
    ;;
  macos)
    SDK=macosx
    ARCH=arm64
    MIN_VER=11.0
    MIN_FLAG="-mmacosx-version-min=${MIN_VER}"
    MESON_CROSS="$ROOT/cross/macos-arm64.ini"
    HOST_TRIPLE=aarch64-apple-darwin
    OPENSSL_TARGET=darwin64-arm64-cc
    PLATFORM_FAMILY=macos
    ;;
  macos-intel)
    SDK=macosx
    ARCH=x86_64
    MIN_VER=14.0
    MIN_FLAG="-mmacosx-version-min=${MIN_VER}"
    MESON_CROSS="$ROOT/cross/macos-x86_64.ini"
    HOST_TRIPLE=x86_64-apple-darwin
    OPENSSL_TARGET=darwin64-x86_64-cc
    PLATFORM_FAMILY=macos
    ;;
  *)
    echo "PLATFORM must be ios|tvos|macos|macos-intel" >&2
    return 1 2>/dev/null || exit 1
    ;;
esac

# ios/tvos keep PLATFORM_FAMILY equal to PLATFORM.
: "${PLATFORM_FAMILY:=$PLATFORM}"

MESON_NATIVE="$ROOT/cross/native-darwin.ini"
export PLATFORM PLATFORM_FAMILY SDK ARCH JOBS MPV_SRC FFMPEG_SRC SRC_DIR MESON_CROSS MESON_NATIVE ROOT DIST
export HOST_TRIPLE OPENSSL_TARGET MIN_VER MIN_FLAG
export PREFIX="$DIST/${PLATFORM_FAMILY}-${ARCH}"
export SDKROOT="$(xcrun --sdk "$SDK" --show-sdk-path)"
export CC="$(xcrun --sdk "$SDK" -find clang)"
export CXX="$(xcrun --sdk "$SDK" -find clang++)"
export AR="$(xcrun --sdk "$SDK" -find ar)"
export RANLIB="$(xcrun --sdk "$SDK" -find ranlib)"
export STRIP="$(xcrun --sdk "$SDK" -find strip)"
export NM="$(xcrun --sdk "$SDK" -find nm)"
export CMAKE="$(xcrun -f cmake 2>/dev/null || command -v cmake)"
export NINJA="$(command -v ninja)"

# -fembed-bitcode-marker removed: Xcode 14+ / 27 rejects bitcode and can break linking
export CFLAGS="-arch $ARCH $MIN_FLAG -isysroot $SDKROOT"
export CXXFLAGS="$CFLAGS"
export CPPFLAGS="-arch $ARCH $MIN_FLAG -isysroot $SDKROOT"
export LDFLAGS="-arch $ARCH $MIN_FLAG -isysroot $SDKROOT"
export PKG_CONFIG="$(command -v pkg-config)"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
# Restrict search to PREFIX only (blocks Homebrew). Do NOT set
# PKG_CONFIG_SYSROOT_DIR — it would prefix absolute PREFIX paths with SDKROOT.
unset PKG_CONFIG_SYSROOT_DIR || true
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export PATH="$PREFIX/bin:$PATH"
export CMAKE_PREFIX_PATH="$PREFIX"

mkdir -p "$PREFIX" "$SRC_DIR" "$ROOT/build"

stamp_file() {
  local id="$1"
  echo "$PREFIX/.stamp-${id}"
}

has_stamp() {
  [[ -f "$(stamp_file "$1")" ]]
}

mark_stamp() {
  local id="$1"
  date -u +"%Y-%m-%dT%H:%M:%SZ" >"$(stamp_file "$id")"
  echo "stamp: $id -> $(stamp_file "$id")"
}

require_src() {
  local name="$1"
  local path="$SRC_DIR/$name"
  if [[ ! -d "$path" ]]; then
    echo "missing source: $path — run ./fetch-sources.sh first" >&2
    return 1 2>/dev/null || exit 1
  fi
  echo "$path"
}

meson_setup_common() {
  # Args: build_dir source_dir [extra meson args...]
  local build_dir="$1"
  local source_dir="$2"
  shift 2
  local -a args=(
    setup "$build_dir" "$source_dir"
    --prefix="$PREFIX"
    --libdir=lib
    --default-library=static
    --buildtype=release
    --native-file "$MESON_NATIVE"
    --cross-file "$MESON_CROSS"
    -Dprefix="$PREFIX"
  )
  meson "${args[@]}" "$@"
}

echo "PLATFORM=$PLATFORM SDK=$SDK ARCH=$ARCH PREFIX=$PREFIX"
echo "SDKROOT=$SDKROOT"
echo "MPV_SRC=$MPV_SRC"
echo "FFMPEG_SRC=$FFMPEG_SRC"
