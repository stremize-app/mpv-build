#!/usr/bin/env bash
# Clone / update pinned dependency sources into mpv-build/src/
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC="$ROOT/src"
mkdir -p "$SRC"

clone_pin() {
  local name="$1"
  local url="$2"
  local ref="$3"
  local recursive="${4:-}"
  local dest="$SRC/$name"
  # bash 3.2 + set -u: empty "${arr[@]}" is unbound — use explicit branches
  if [[ -d "$dest/.git" ]]; then
    echo "==> update $name ($ref)"
    git -C "$dest" fetch --depth 1 origin "$ref" 2>/dev/null \
      || git -C "$dest" fetch --tags --depth 1 origin "refs/tags/$ref:refs/tags/$ref" 2>/dev/null \
      || git -C "$dest" fetch --unshallow 2>/dev/null \
      || true
    git -C "$dest" checkout -q "$ref" \
      || git -C "$dest" checkout -q "tags/$ref" \
      || { echo "failed to checkout $ref in $dest" >&2; exit 1; }
    if [[ "$recursive" == "recursive" ]]; then
      git -C "$dest" submodule update --init --recursive
    fi
  else
    echo "==> clone $name ($ref)"
    rm -rf "$dest"
    if [[ "$recursive" == "recursive" ]]; then
      if ! git clone --depth 1 --branch "$ref" --recurse-submodules "$url" "$dest" 2>/dev/null; then
        git clone --recurse-submodules "$url" "$dest"
        git -C "$dest" checkout -q "$ref"
        git -C "$dest" submodule update --init --recursive
      fi
    else
      if ! git clone --depth 1 --branch "$ref" "$url" "$dest" 2>/dev/null; then
        git clone "$url" "$dest"
        git -C "$dest" checkout -q "$ref"
      fi
    fi
  fi
}

# Pinned versions (adjust here when upgrading)
clone_pin openssl    https://github.com/openssl/openssl.git              openssl-3.3.2
clone_pin libxml2    https://github.com/GNOME/libxml2.git                v2.13.5
clone_pin freetype   https://gitlab.freedesktop.org/freetype/freetype.git VER-2-13-3
clone_pin fribidi    https://github.com/fribidi/fribidi.git              v1.0.16
clone_pin harfbuzz   https://github.com/harfbuzz/harfbuzz.git            10.1.0
clone_pin libass     https://github.com/libass/libass.git                0.17.3
clone_pin dav1d      https://code.videolan.org/videolan/dav1d.git        1.5.0
clone_pin libdovi    https://github.com/quietvoid/dovi_tool.git          2.1.2
clone_pin lcms2      https://github.com/mm2/Little-CMS.git               lcms2.16
clone_pin shaderc    https://github.com/google/shaderc.git               v2024.3
clone_pin MoltenVK   https://github.com/KhronosGroup/MoltenVK.git        v1.2.11 recursive
clone_pin libplacebo https://github.com/haasn/libplacebo.git             v7.360.1 recursive
# Apple FFmpeg / mpv forks (override with FFMPEG_SRC / MPV_SRC).
# Clone into the repo only when the destination is missing.
ensure_apple_src() {
  local dest="$1"
  local url="$2"
  local marker="$3"
  local label="$4"
  if [[ -d "$dest/$marker" ]]; then
    echo "==> $label source: $dest"
    return 0
  fi
  if [[ -e "$dest" ]]; then
    echo "ERROR: $dest exists but is incomplete (missing $marker)" >&2
    echo "Fix or remove it, or set FFMPEG_SRC / MPV_SRC to a valid tree." >&2
    exit 1
  fi
  echo "==> clone $label from $url -> $dest"
  mkdir -p "$(dirname "$dest")"
  if ! git clone --depth 1 --branch master "$url" "$dest" 2>/dev/null; then
    git clone "$url" "$dest"
  fi
  if [[ ! -d "$dest/$marker" ]]; then
    echo "ERROR: cloned $label is incomplete: $dest (missing $marker)" >&2
    exit 1
  fi
}

FFMPEG_SRC="${FFMPEG_SRC:-$ROOT/FFmpeg}"
MPV_SRC="${MPV_SRC:-$ROOT/mpv}"
ensure_apple_src "$FFMPEG_SRC" "https://github.com/stremize-app/FFmpeg.git" "libavcodec" "ffmpeg"
ensure_apple_src "$MPV_SRC" "https://github.com/stremize-app/mpv.git" "meson.build" "mpv"
echo "==> ffmpeg source: $FFMPEG_SRC (Metal + Dolby Vision live in-tree)"
echo "==> mpv source: $MPV_SRC"
# shaderc needs third_party deps for a standalone build
if [[ -d "$SRC/shaderc" ]]; then
  echo "==> shaderc: sync third_party (git-sync-deps)"
  (
    cd "$SRC/shaderc"
    python3 ./utils/git-sync-deps
  )
fi

# MoltenVK fetches its own dependencies on first build via fetchDependencies;
# we only ensure the repo is present here.

# libdovi: quietvoid/dovi_tool repo — C library lives under dolby_vision/
if [[ -d "$SRC/libdovi/dolby_vision" && ! -e "$SRC/libdovi-src" ]]; then
  ln -sfn "$SRC/libdovi/dolby_vision" "$SRC/libdovi-src"
fi

echo "Sources ready under $SRC"
ls -1 "$SRC"
