#!/usr/bin/env bash
# Package device slices into XCFrameworks.
# Requires prior builds: dist/ios-arm64, dist/tvos-arm64, dist/macos-arm64
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

DIST="$ROOT/dist"
OUT="$DIST/xcframeworks"
mkdir -p "$OUT"

IOS="$DIST/ios-arm64"
TVOS="$DIST/tvos-arm64"
MAC="$DIST/macos-arm64"

for p in "$IOS" "$TVOS" "$MAC"; do
  if [[ ! -d "$p/lib" ]]; then
    echo "missing $p — build all platforms first" >&2
    exit 1
  fi
done

# lib basename without "lib" / ".a"  →  XCFramework product name
make_xcf() {
  local lib="$1"      # e.g. mpv  (matches libmpv.a)
  local outname="$2"  # e.g. Libmpv
  local ios_lib="$IOS/lib/lib${lib}.a"
  local tvos_lib="$TVOS/lib/lib${lib}.a"
  local mac_lib="$MAC/lib/lib${lib}.a"

  for f in "$ios_lib" "$tvos_lib" "$mac_lib"; do
    if [[ ! -f "$f" ]]; then
      echo "skip ${outname}: missing $f"
      return 0
    fi
  done

  local dest="$OUT/${outname}.xcframework"
  rm -rf "$dest"

  local -a args=(-create-xcframework)
  args+=(-library "$ios_lib")
  [[ -d "$IOS/include" ]] && args+=(-headers "$IOS/include")
  args+=(-library "$tvos_lib")
  [[ -d "$TVOS/include" ]] && args+=(-headers "$TVOS/include")
  args+=(-library "$mac_lib")
  [[ -d "$MAC/include" ]] && args+=(-headers "$MAC/include")
  args+=(-output "$dest")

  echo "==> $outname.xcframework"
  xcodebuild "${args[@]}"
}

make_xcf mpv        Libmpv
make_xcf avcodec    Libavcodec
make_xcf avformat   Libavformat
make_xcf avutil     Libavutil
make_xcf avfilter   Libavfilter
make_xcf swscale    Libswscale
make_xcf swresample Libswresample
make_xcf placebo    Libplacebo
make_xcf ass        Libass
make_xcf dav1d      Libdav1d
make_xcf freetype   Libfreetype
make_xcf harfbuzz   Libharfbuzz
make_xcf fribidi    Libfribidi
make_xcf xml2       Libxml2
make_xcf ssl        Libssl
make_xcf crypto     Libcrypto
make_xcf lcms2      Liblcms2
make_xcf dovi       Libdovi
make_xcf MoltenVK   LibMoltenVK

if [[ -f "$IOS/lib/libshaderc_combined.a" ]]; then
  make_xcf shaderc_combined Libshaderc
else
  make_xcf shaderc Libshaderc
fi

echo "XCFrameworks in $OUT"
ls -1 "$OUT"
