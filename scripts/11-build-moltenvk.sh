#!/usr/bin/env bash
# Usage: ./11-build-moltenvk.sh ios|tvos|macos
# Builds MoltenVK + installs vulkan headers / ICD / xcframework libs into PREFIX.
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=11-moltenvk
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src MoltenVK)"

case "$PLATFORM" in
  ios)
    MVK_FETCH=--ios
    MVK_MAKE=ios
    MVK_PACKAGE=iOS
    ;;
  tvos)
    MVK_FETCH=--tvos
    MVK_MAKE=tvos
    MVK_PACKAGE=tvOS
    ;;
  macos)
    MVK_FETCH=--macos
    MVK_MAKE=macos
    MVK_PACKAGE=macOS
    ;;
  macos-intel)
    MVK_FETCH=--macos
    MVK_MAKE=macos
    MVK_PACKAGE=macOS
    ;;
esac

cd "$SRC"

# Xcode 27+ rejects older deployment targets used by MoltenVK 1.2.x
bump_mvk_deployment_targets() {
  local f
  while IFS= read -r f; do
    # Safe in-place edits for known obsolete mins
    sed -i '' \
      -e 's/IPHONEOS_DEPLOYMENT_TARGET = 9\.[0-9];/IPHONEOS_DEPLOYMENT_TARGET = 15.0;/g' \
      -e 's/IPHONEOS_DEPLOYMENT_TARGET = 1[0-4]\.[0-9];/IPHONEOS_DEPLOYMENT_TARGET = 15.0;/g' \
      -e 's/TVOS_DEPLOYMENT_TARGET = 9\.[0-9];/TVOS_DEPLOYMENT_TARGET = 15.0;/g' \
      -e 's/TVOS_DEPLOYMENT_TARGET = 1[0-4]\.[0-9];/TVOS_DEPLOYMENT_TARGET = 15.0;/g' \
      -e 's/MACOSX_DEPLOYMENT_TARGET = 10\.[0-9]*;/MACOSX_DEPLOYMENT_TARGET = 12.0;/g' \
      -e 's/MACOSX_DEPLOYMENT_TARGET = 11\.[0-9]*;/MACOSX_DEPLOYMENT_TARGET = 12.0;/g' \
      "$f"
  done < <(find "$SRC" -name 'project.pbxproj' -print)
}
bump_mvk_deployment_targets

# Fetch + build external deps (Vulkan-Headers, SPIRV-Cross, etc.)
# Re-run when headers exist but Release products are missing (failed prior attempt).
NEED_FETCH=0
if [[ ! -d "External/Vulkan-Headers" ]]; then
  NEED_FETCH=1
elif [[ ! -d "External/build/Intermediates/iOS/Build/Products/Release" \
     && ! -d "External/build/Intermediates/macOS/Build/Products/Release" \
     && ! -d "External/build/Intermediates/tvOS/Build/Products/Release" ]]; then
  # Platform-specific product dir may appear after a successful fetch for that platform
  NEED_FETCH=1
fi
# Always re-fetch for the current platform if its Intermediates product is missing
case "$PLATFORM" in
  ios)   [[ -d External/build/Intermediates/iOS/Build/Products/Release ]] || NEED_FETCH=1 ;;
  tvos)  [[ -d External/build/Intermediates/tvOS/Build/Products/Release ]] || NEED_FETCH=1 ;;
  macos|macos-intel) [[ -d External/build/Intermediates/macOS/Build/Products/Release ]] || NEED_FETCH=1 ;;
esac

if [[ "$NEED_FETCH" == "1" ]]; then
  echo "==> MoltenVK fetchDependencies ($MVK_FETCH)"
  ./fetchDependencies "$MVK_FETCH" -v
  bump_mvk_deployment_targets
fi

echo "==> MoltenVK build $MVK_MAKE (ARCHS=$ARCH)"
# Use make for the documented Apple platform targets
make "$MVK_MAKE" ARCHS="$ARCH" ONLY_ACTIVE_ARCH=NO -j"$JOBS"

# Install headers + static/dynamic pieces into PREFIX
mkdir -p "$PREFIX/include" "$PREFIX/lib" "$PREFIX/lib/pkgconfig" "$PREFIX/share/vulkan"

# Vulkan headers from External
if [[ -d External/Vulkan-Headers/include/vulkan ]]; then
  rsync -a External/Vulkan-Headers/include/ "$PREFIX/include/"
fi

# MoltenVK v1.2+ packages under Package/Latest/MoltenVK/{static,dynamic}/
XC_CANDIDATES=(
  "$SRC/Package/Latest/MoltenVK/static/MoltenVK.xcframework"
  "$SRC/Package/$MVK_PACKAGE/MoltenVK.xcframework"
  "$SRC/Package/Latest/MoltenVK/dynamic/MoltenVK.xcframework"
)
XC=""
for cand in "${XC_CANDIDATES[@]}"; do
  if [[ -d "$cand" ]]; then
    XC="$cand"
    break
  fi
done

if [[ -n "$XC" ]]; then
  case "$PLATFORM" in
    ios)          SLICE="ios-arm64" ;;
    tvos)         SLICE="tvos-arm64" ;;
    macos)        SLICE="macos-arm64" ;;
    macos-intel)  SLICE="macos-x86_64" ;;
  esac
  FW="$XC/$SLICE"
  if [[ ! -d "$FW" ]]; then
    if [[ "$ARCH" == "x86_64" ]]; then
      FW="$(find "$XC" -maxdepth 1 -type d \( -name 'macos-x86_64' -o -name '*x86_64*' \) | head -1)"
    else
      FW="$(find "$XC" -maxdepth 1 -type d -name '*arm64*' ! -name '*simulator*' | head -1)"
    fi
  fi
  if [[ -d "$FW" ]]; then
    if [[ -f "$FW/libMoltenVK.a" ]]; then
      cp -f "$FW/libMoltenVK.a" "$PREFIX/lib/"
    elif [[ -f "$FW/MoltenVK.framework/MoltenVK" ]]; then
      # Dynamic framework binary — still usable for linking when renamed carefully;
      # prefer static if available elsewhere.
      cp -f "$FW/MoltenVK.framework/MoltenVK" "$PREFIX/lib/libMoltenVK.a"
    fi
    if [[ -d "$FW/Headers" ]]; then
      mkdir -p "$PREFIX/include/MoltenVK"
      rsync -a "$FW/Headers/" "$PREFIX/include/MoltenVK/"
    elif [[ -d "$FW/MoltenVK.framework/Headers" ]]; then
      mkdir -p "$PREFIX/include/MoltenVK"
      rsync -a "$FW/MoltenVK.framework/Headers/" "$PREFIX/include/MoltenVK/"
    fi
  fi
fi

# Also copy from build products if Package layout differs
if [[ ! -f "$PREFIX/lib/libMoltenVK.a" ]]; then
  CANDIDATE="$(find "$SRC" -name 'libMoltenVK.a' | head -1 || true)"
  if [[ -n "$CANDIDATE" ]]; then
    cp -f "$CANDIDATE" "$PREFIX/lib/"
  fi
fi

# pkg-config for vulkan (MoltenVK provides the implementation)
cat >"$PREFIX/lib/pkgconfig/vulkan.pc" <<EOF
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: Vulkan-Loader
Description: MoltenVK Vulkan implementation
Version: 1.3.280
Libs: -L\${libdir} -lMoltenVK -framework Metal -framework Foundation -framework QuartzCore -framework CoreGraphics
Cflags: -I\${includedir}
EOF

# ICD / layer path hints for runtime (optional for static link)
mkdir -p "$PREFIX/share/vulkan/icd.d"
cat >"$PREFIX/share/vulkan/icd.d/MoltenVK_icd.json" <<EOF
{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "$PREFIX/lib/libMoltenVK.a",
    "api_version": "1.3.0"
  }
}
EOF

if [[ ! -f "$PREFIX/lib/libMoltenVK.a" && ! -f "$PREFIX/include/vulkan/vulkan.h" ]]; then
  echo "MoltenVK install incomplete — check Package/Latest output" >&2
  exit 1
fi

if [[ -f "$PREFIX/lib/libMoltenVK.a" ]]; then
  if ! lipo -info "$PREFIX/lib/libMoltenVK.a" 2>/dev/null | grep -qw "$ARCH"; then
    echo "MoltenVK archive has no $ARCH slice:" >&2
    lipo -info "$PREFIX/lib/libMoltenVK.a" >&2 || true
    exit 1
  fi
  if lipo -info "$PREFIX/lib/libMoltenVK.a" 2>/dev/null | grep -q 'Architectures in the fat file'; then
    echo "==> thinning libMoltenVK.a to $ARCH"
    lipo -thin "$ARCH" "$PREFIX/lib/libMoltenVK.a" -output "$PREFIX/lib/libMoltenVK.a.thin"
    mv "$PREFIX/lib/libMoltenVK.a.thin" "$PREFIX/lib/libMoltenVK.a"
  fi
fi

mark_stamp "$STAMP"
echo "OK: MoltenVK -> $PREFIX"
