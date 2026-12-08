#!/usr/bin/env bash
# Usage: ./10-build-shaderc.sh ios|tvos|macos
# Builds static libshaderc_combined for libplacebo Vulkan glslang path.
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=10-shaderc
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src shaderc)"
BUILD="$ROOT/build/shaderc-$PLATFORM-$ARCH"
rm -rf "$BUILD"
mkdir -p "$BUILD"

# Ensure third_party is present (fetch-sources runs git-sync-deps)
if [[ ! -d "$SRC/third_party/glslang" ]]; then
  echo "shaderc third_party missing — re-run ./fetch-sources.sh" >&2
  exit 1
fi

CMAKE_ARGS=(
  -S "$SRC"
  -B "$BUILD"
  -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_INSTALL_PREFIX="$PREFIX"
  -DCMAKE_SYSTEM_NAME=Darwin
  -DCMAKE_OSX_ARCHITECTURES="$ARCH"
  -DCMAKE_OSX_SYSROOT="$SDKROOT"
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_VER"
  -DCMAKE_C_COMPILER="$CC"
  -DCMAKE_CXX_COMPILER="$CXX"
  -DCMAKE_C_FLAGS="$CFLAGS"
  -DCMAKE_CXX_FLAGS="$CXXFLAGS"
  -DSHADERC_SKIP_TESTS=ON
  -DSHADERC_SKIP_EXAMPLES=ON
  -DSHADERC_SKIP_COPYRIGHT_CHECK=ON
  -DSPIRV_SKIP_EXECUTABLES=ON
  -DSPIRV_SKIP_TESTS=ON
  -DENABLE_GLSLANG_BINARIES=OFF
  -DBUILD_SHARED_LIBS=OFF
)

if [[ "${PLATFORM_FAMILY}" != "macos" ]]; then
  CMAKE_ARGS+=(-DCMAKE_SYSTEM_PROCESSOR="$ARCH")
fi

cmake "${CMAKE_ARGS[@]}"
cmake --build "$BUILD" --parallel "$JOBS"
cmake --install "$BUILD"

# libplacebo looks for shaderc via pkg-config; ensure .pc exists
if [[ ! -f "$PREFIX/lib/pkgconfig/shaderc.pc" && ! -f "$PREFIX/lib/pkgconfig/shaderc_combined.pc" ]]; then
  mkdir -p "$PREFIX/lib/pkgconfig"
  # Prefer combined static archive if present
  LIBNAME=shaderc_combined
  if [[ ! -f "$PREFIX/lib/lib${LIBNAME}.a" ]]; then
    LIBNAME=shaderc
  fi
  cat >"$PREFIX/lib/pkgconfig/shaderc.pc" <<EOF
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: shaderc
Description: A library for compiling shader strings into SPIR-V
Version: 2024.3
Libs: -L\${libdir} -l${LIBNAME} -lstdc++
Cflags: -I\${includedir}
EOF
fi

mark_stamp "$STAMP"
echo "OK: shaderc -> $PREFIX"
