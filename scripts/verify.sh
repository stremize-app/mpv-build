#!/usr/bin/env bash
# Usage: ./verify.sh ios|tvos|macos
# Post-build checks: artifacts, LGPL/config, arch, symbols, pkg-config,
# optional XCFrameworks, and (macos only) decode smoke tests.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=env.sh
source "./env.sh" "$1"

PASS=0
FAIL=0
WARN=0

pass() {
  echo "  PASS: $*"
  PASS=$((PASS + 1))
}

fail() {
  echo "  FAIL: $*" >&2
  FAIL=$((FAIL + 1))
}

warn() {
  echo "  WARN: $*" >&2
  WARN=$((WARN + 1))
}

section() {
  echo
  echo "==> $*"
}

require_file() {
  local f="$1"
  local label="${2:-$f}"
  if [[ -f "$f" ]]; then
    pass "$label"
  else
    fail "missing $label"
  fi
}

require_dir() {
  local d="$1"
  local label="${2:-$d}"
  if [[ -d "$d" ]]; then
    pass "$label"
  else
    fail "missing $label"
  fi
}

# ---------------------------------------------------------------------------
section "1. Artifacts ($PLATFORM @ $PREFIX)"

REQUIRED_STAMPS=(
  01-openssl
  02-libxml2
  03-freetype
  04-fribidi
  05-harfbuzz
  06-libass
  07-dav1d
  09-lcms2
  10-shaderc
  11-moltenvk
  12-libplacebo
  13-ffmpeg
  14-mpv
)

for s in "${REQUIRED_STAMPS[@]}"; do
  if has_stamp "$s"; then
    pass "stamp $s"
  else
    fail "stamp $s (run ./build-all.sh $PLATFORM)"
  fi
done

if has_stamp 08-libdovi; then
  pass "stamp 08-libdovi"
else
  warn "stamp 08-libdovi absent (optional if SKIP_LIBDOVI=1)"
fi

REQUIRED_LIBS=(
  libavcodec.a
  libavformat.a
  libavutil.a
  libavfilter.a
  libswscale.a
  libswresample.a
  libmpv.a
  libdav1d.a
  libass.a
  libfreetype.a
  libharfbuzz.a
  libfribidi.a
  libxml2.a
  libssl.a
  libcrypto.a
  liblcms2.a
  libplacebo.a
  libMoltenVK.a
)

for lib in "${REQUIRED_LIBS[@]}"; do
  require_file "$PREFIX/lib/$lib" "lib/$lib"
done

if [[ -f "$PREFIX/lib/libshaderc_combined.a" ]]; then
  pass "lib/libshaderc_combined.a"
elif [[ -f "$PREFIX/lib/libshaderc.a" ]]; then
  pass "lib/libshaderc.a"
else
  fail "missing libshaderc(_combined).a"
fi

if [[ -f "$PREFIX/lib/libdovi.a" ]]; then
  pass "lib/libdovi.a"
else
  warn "lib/libdovi.a absent (optional)"
fi

require_file "$PREFIX/include/libavcodec/avcodec.h" "include/libavcodec/avcodec.h"
require_file "$PREFIX/include/libavformat/avformat.h" "include/libavformat/avformat.h"
require_file "$PREFIX/include/mpv/client.h" "include/mpv/client.h"
require_file "$PREFIX/include/dav1d/dav1d.h" "include/dav1d/dav1d.h"

# ---------------------------------------------------------------------------
section "2. FFmpeg LGPL / configure"

FF_BUILD="$ROOT/build/ffmpeg-$PLATFORM-$ARCH"
CONFIG_H="$FF_BUILD/config.h"

if [[ ! -f "$CONFIG_H" ]]; then
  fail "missing $CONFIG_H — rebuild 13-build-ffmpeg.sh $PLATFORM"
else
  pass "config.h present"

  config_val() {
    # Prints 0/1 or empty if undefined
    local key="$1"
    local line
    line="$(grep -E "^#define[[:space:]]+${key}[[:space:]]+" "$CONFIG_H" | head -1 || true)"
    if [[ -z "$line" ]]; then
      echo ""
      return
    fi
    echo "$line" | awk '{print $3}'
  }

  expect_config() {
    local key="$1"
    local want="$2"
    local got
    got="$(config_val "$key")"
    if [[ "$got" == "$want" ]]; then
      pass "$key=$want"
    else
      fail "$key expected $want, got '${got:-undefined}'"
    fi
  }

  forbid_enabled() {
    local key="$1"
    local got
    got="$(config_val "$key")"
    if [[ "$got" == "1" ]]; then
      fail "$key=1 (must not be enabled for LGPL build)"
    else
      pass "$key not enabled (${got:-undefined})"
    fi
  }

  expect_config CONFIG_GPL 0
  expect_config CONFIG_NONFREE 0
  expect_config CONFIG_VIDEOTOOLBOX 1
  expect_config CONFIG_LIBDAV1D 1
  expect_config CONFIG_OPENSSL 1
  expect_config CONFIG_LIBXML2 1

  forbid_enabled CONFIG_LIBX264
  forbid_enabled CONFIG_LIBX265
  forbid_enabled CONFIG_LIBXVID
  forbid_enabled CONFIG_LIBPOSTPROC
fi

VT_SRC="$FFMPEG_SRC/libavcodec/videotoolbox.c"
if [[ -f "$VT_SRC" ]]; then
  if grep -q 'kCVPixelBufferMetalCompatibilityKey' "$VT_SRC"; then
    pass "VideoToolbox Metal patch applied"
  else
    fail "VideoToolbox Metal patch missing in $VT_SRC"
  fi
  if grep -q 'videotoolbox_dvcc_extradata_create' "$VT_SRC"; then
    pass "VideoToolbox Dolby Vision support present"
  else
    fail "VideoToolbox Dolby Vision support missing in $VT_SRC"
  fi
else
  warn "ffmpeg source missing at $VT_SRC — skip Metal/DOVI checks"
fi

# ---------------------------------------------------------------------------
section "3. mpv LGPL (gpl=false)"

MPV_BUILD="$ROOT/build/mpv-$PLATFORM-$ARCH"
MPV_OPTS="$MPV_BUILD/meson-info/intro-buildoptions.json"

if [[ ! -f "$MPV_OPTS" ]]; then
  fail "missing $MPV_OPTS — rebuild 14-build-mpv.sh $PLATFORM"
else
  set +e
  python3 -c '
import json, sys
path = sys.argv[1]
data = json.load(open(path))
for opt in data:
    if opt.get("name") == "gpl":
        val = opt.get("value")
        ok = val is False or str(val).lower() in ("false", "0")
        sys.exit(0 if ok else 1)
sys.exit(2)
' "$MPV_OPTS"
  rc=$?
  set -e
  if [[ $rc -eq 0 ]]; then
    pass "meson gpl=false"
  elif [[ $rc -eq 2 ]]; then
    fail "meson option gpl not found in $MPV_OPTS"
  else
    fail "meson gpl is not false"
  fi
fi

# ---------------------------------------------------------------------------
section "4. Architecture / platform"

PROBE_LIB="$PREFIX/lib/libavcodec.a"
if [[ -f "$PROBE_LIB" ]]; then
  LIPO_OUT="$(lipo -info "$PROBE_LIB" 2>&1 || true)"
  if echo "$LIPO_OUT" | grep -qw "$ARCH"; then
    pass "lipo $ARCH ($PROBE_LIB)"
  else
    fail "lipo expected $ARCH: $LIPO_OUT"
  fi

  # For thin static archives, otool -l on .a may be noisy; try first object via ar if needed.
  OTOOL_OUT="$(otool -l "$PROBE_LIB" 2>/dev/null || true)"
  if echo "$OTOOL_OUT" | grep -q 'LC_BUILD_VERSION\|LC_VERSION_MIN'; then
    case "$PLATFORM" in
      ios)
        if echo "$OTOOL_OUT" | grep -qi 'platform ios\|IOS'; then
          pass "otool platform suggests iOS"
        else
          # Static .a often lacks platform load commands on all members — warn
          warn "otool platform not clearly iOS (common for some .a layouts)"
        fi
        ;;
      tvos)
        if echo "$OTOOL_OUT" | grep -qi 'tvos\|TVOS\|platform 3'; then
          pass "otool platform suggests tvOS"
        else
          warn "otool platform not clearly tvOS (common for some .a layouts)"
        fi
        ;;
      macos)
        if echo "$OTOOL_OUT" | grep -qi 'macos\|MACOS\|platform 1'; then
          pass "otool platform suggests macOS"
        else
          warn "otool platform not clearly macOS (common for some .a layouts)"
        fi
        ;;
    esac

    MINOS_LINE="$(echo "$OTOOL_OUT" | grep -E 'minos|version[[:space:]]+[0-9]' | head -3 || true)"
    if [[ -n "$MINOS_LINE" ]]; then
      pass "otool version info: $(echo "$MINOS_LINE" | tr '\n' ' ' | sed 's/  */ /g')"
    else
      warn "no minos/version lines in otool -l (archive may not expose LC_BUILD_VERSION)"
    fi
  else
    warn "otool -l produced no version load commands for $PROBE_LIB"
  fi
else
  fail "cannot probe arch — missing $PROBE_LIB"
fi

# ---------------------------------------------------------------------------
section "5. Symbols"

nm_has() {
  local archive="$1"
  local pattern="$2"
  local label="$3"
  if [[ ! -f "$archive" ]]; then
    fail "nm skip — missing $archive"
    return
  fi
  if nm -gU "$archive" 2>/dev/null | grep -E "$pattern" >/dev/null; then
    pass "nm $label"
  elif nm -g "$archive" 2>/dev/null | grep -E "$pattern" >/dev/null; then
    pass "nm $label"
  else
    # Some symbols are local; try strings as weaker signal for VT
    if [[ "$label" == *videotoolbox* ]] && strings "$archive" 2>/dev/null | grep -qi videotoolbox; then
      pass "strings videotoolbox present in $(basename "$archive")"
    else
      fail "nm missing pattern /$pattern/ in $(basename "$archive") ($label)"
    fi
  fi
}

nm_has "$PREFIX/lib/libavcodec.a" 'videotoolbox|VideoToolbox|ff_videotoolbox' "videotoolbox in libavcodec"
nm_has "$PREFIX/lib/libdav1d.a" 'dav1d_open|dav1d_get_picture' "dav1d API in libdav1d"
nm_has "$PREFIX/lib/libmpv.a" 'mpv_initialize' "mpv_initialize"
nm_has "$PREFIX/lib/libmpv.a" 'mpv_command' "mpv_command"
nm_has "$PREFIX/lib/libssl.a" 'SSL_CTX_new|SSL_new' "OpenSSL in libssl"

# ---------------------------------------------------------------------------
section "6. pkg-config"

export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

for mod in libavcodec libavformat libavutil libmpv dav1d; do
  if ver="$(pkg-config --modversion "$mod" 2>/dev/null)"; then
    pass "pkg-config $mod=$ver"
  else
    fail "pkg-config missing module $mod"
  fi
done

LIBS_LINE="$(pkg-config --libs --static libavcodec 2>/dev/null || true)"
if [[ -z "$LIBS_LINE" ]]; then
  fail "pkg-config --libs --static libavcodec failed"
else
  if echo "$LIBS_LINE" | grep -F "$PREFIX" >/dev/null; then
    pass "pkg-config libs reference PREFIX"
  else
    fail "pkg-config libs do not reference PREFIX: $LIBS_LINE"
  fi
  if [[ "$PLATFORM" != "macos" ]]; then
    if echo "$LIBS_LINE" | grep -E '/opt/homebrew|/usr/local/Cellar' >/dev/null; then
      fail "pkg-config libs pull Homebrew paths on $PLATFORM: $LIBS_LINE"
    else
      pass "pkg-config libs free of Homebrew paths"
    fi
  fi
fi

# ---------------------------------------------------------------------------
section "7. XCFrameworks (optional)"

XCF_DIR="$DIST/xcframeworks"
if [[ ! -d "$XCF_DIR" ]]; then
  warn "no $XCF_DIR — skip (run ./15-package-xcframework.sh after all platforms)"
else
  for name in Libmpv Libavcodec; do
    xf="$XCF_DIR/${name}.xcframework"
    if [[ -d "$xf" && -f "$xf/Info.plist" ]]; then
      pass "$name.xcframework + Info.plist"
    else
      fail "incomplete $xf"
    fi
  done
fi

# ---------------------------------------------------------------------------
section "8. Decode smoke (macos only)"

ensure_sample() {
  local dest="$1"
  shift
  local url
  if [[ -f "$dest" && -s "$dest" ]]; then
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  for url in "$@"; do
    echo "  downloading $(basename "$dest") from $url"
    if curl -fsSL --connect-timeout 20 --max-time 120 -o "$dest.partial" "$url"; then
      mv "$dest.partial" "$dest"
      return 0
    fi
    rm -f "$dest.partial"
  done
  return 1
}

if [[ "$PLATFORM" != "macos" ]]; then
  warn "decode smoke skipped on $PLATFORM (run ./verify.sh macos on host)"
else
  TESTDATA="$ROOT/testdata"
  mkdir -p "$TESTDATA" "$ROOT/build/verify-$PLATFORM-$ARCH"
  H264="$TESTDATA/sample-h264.mp4"
  AV1="$TESTDATA/sample-av1.webm"

  if ensure_sample "$H264" \
    "https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4" \
    "https://filesamples.com/samples/video/mp4/sample_640x360.mp4"; then
    pass "testdata H.264 sample"
  else
    fail "could not download H.264 sample"
  fi

  if ensure_sample "$AV1" \
    "https://raw.githubusercontent.com/chromium/chromium/main/media/test/data/bear-av1.webm" \
    "https://github.com/chromium/chromium/raw/main/media/test/data/bear-av1.webm"; then
    pass "testdata AV1 sample"
  else
    fail "could not download AV1 sample"
  fi

  SMOKE_BIN="$ROOT/build/verify-$PLATFORM-$ARCH/decode-smoke"
  SMOKE_SRC="$ROOT/tools/decode-smoke.c"

  if [[ ! -f "$SMOKE_SRC" ]]; then
    fail "missing $SMOKE_SRC"
  elif [[ ! -f "$PREFIX/lib/libavcodec.a" || ! -f "$PREFIX/lib/libavformat.a" ]]; then
    fail "skip decode compile — FFmpeg libs not installed in PREFIX"
  else
    PC_CFLAGS="$(pkg-config --cflags libavformat libavcodec libavutil 2>/dev/null || true)"
    PC_LIBS="$(pkg-config --libs --static libavformat libavcodec libavutil 2>/dev/null || true)"

    FRAMEWORKS=(
      -framework VideoToolbox
      -framework CoreMedia
      -framework CoreVideo
      -framework CoreFoundation
      -framework AudioToolbox
      -framework Security
      -framework Metal
      -lz
      -liconv
      -lm
      -lbz2
    )

    echo "  compiling decode-smoke..."
    COMPILED=0
    set +e
    # shellcheck disable=SC2086
    clang -std=c11 -O2 \
      -I"$PREFIX/include" \
      $PC_CFLAGS \
      -o "$SMOKE_BIN" "$SMOKE_SRC" \
      -L"$PREFIX/lib" \
      $PC_LIBS \
      "${FRAMEWORKS[@]}"
    rc=$?
    set -e
    if [[ $rc -eq 0 ]]; then
      pass "compile decode-smoke"
      COMPILED=1
    else
      echo "  retry link with explicit archives..."
      set +e
      clang -std=c11 -O2 \
        -I"$PREFIX/include" \
        -o "$SMOKE_BIN" "$SMOKE_SRC" \
        "$PREFIX/lib/libavformat.a" \
        "$PREFIX/lib/libavcodec.a" \
        "$PREFIX/lib/libavutil.a" \
        "$PREFIX/lib/libswresample.a" \
        "$PREFIX/lib/libdav1d.a" \
        "$PREFIX/lib/libssl.a" \
        "$PREFIX/lib/libcrypto.a" \
        "$PREFIX/lib/libxml2.a" \
        "${FRAMEWORKS[@]}"
      rc=$?
      set -e
      if [[ $rc -eq 0 ]]; then
        pass "compile decode-smoke (explicit archives)"
        COMPILED=1
      else
        fail "compile decode-smoke failed"
      fi
    fi

    if [[ "$COMPILED" -eq 1 && -x "$SMOKE_BIN" ]]; then
      if [[ -f "$H264" ]]; then
        set +e
        "$SMOKE_BIN" -n 15 "$H264"
        rc=$?
        set -e
        if [[ $rc -eq 0 ]]; then
          pass "decode H.264 (default decoder)"
        else
          fail "decode H.264 failed"
        fi
        set +e
        "$SMOKE_BIN" -n 10 -c h264_videotoolbox "$H264"
        rc=$?
        set -e
        if [[ $rc -eq 0 ]]; then
          pass "decode H.264 via h264_videotoolbox"
        else
          warn "h264_videotoolbox decode failed (software path may still be OK)"
        fi
      fi

      if [[ -f "$AV1" ]]; then
        set +e
        "$SMOKE_BIN" -n 15 -c libdav1d "$AV1"
        rc=$?
        set -e
        if [[ $rc -eq 0 ]]; then
          pass "decode AV1 via libdav1d"
        else
          set +e
          "$SMOKE_BIN" -n 15 "$AV1"
          rc=$?
          set -e
          if [[ $rc -eq 0 ]]; then
            pass "decode AV1 (default decoder)"
          else
            fail "decode AV1 failed"
          fi
        fi
      fi

      # HTTPS: WARN-only
      HTTPS_URL="https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4"
      set +e
      "$SMOKE_BIN" -n 5 "$HTTPS_URL"
      rc=$?
      set -e
      if [[ $rc -eq 0 ]]; then
        pass "decode HTTPS sample"
      else
        warn "HTTPS decode failed (network/TLS) — non-fatal"
      fi
    fi
  fi
fi

# ---------------------------------------------------------------------------
echo
echo "=== verify $PLATFORM: PASS=$PASS FAIL=$FAIL WARN=$WARN ==="
if [[ "$FAIL" -gt 0 ]]; then
  exit 1
fi
exit 0
