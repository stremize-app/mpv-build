#!/usr/bin/env bash
# Usage: ./08-build-libdovi.sh ios|tvos|macos
# Builds the Rust dolby_vision crate as a static C library (libdovi) via cargo-c.
# Requires: rustup target + cargo-cinstall (`cargo install cargo-c`)
set -euo pipefail
cd "$(dirname "$0")"
source "./env.sh" "$1"

STAMP=08-libdovi
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC_ROOT="$(require_src libdovi)"
SRC="$SRC_ROOT/dolby_vision"
if [[ ! -d "$SRC" ]]; then
  echo "expected $SRC (dovi_tool/dolby_vision) — check fetch-sources.sh pin" >&2
  exit 1
fi

if ! command -v cargo >/dev/null 2>&1; then
  echo "cargo not found — install rustup, or SKIP_LIBDOVI=1" >&2
  exit 1
fi
if ! cargo cinstall -h >/dev/null 2>&1; then
  echo "cargo-c not found. Install with: cargo install cargo-c   (or SKIP_LIBDOVI=1)" >&2
  exit 1
fi

RUST_TARGET=""
case "$PLATFORM" in
  ios)   RUST_TARGET=aarch64-apple-ios ;;
  tvos)
    # tvOS target may require recent rustc; allow skip
    if rustup target list --installed 2>/dev/null | grep -q 'aarch64-apple-tvos' \
       || rustup target add aarch64-apple-tvos 2>/dev/null; then
      RUST_TARGET=aarch64-apple-tvos
    else
      echo "WARN: aarch64-apple-tvos unavailable — skipping libdovi on tvOS" >&2
      mark_stamp "$STAMP"
      exit 0
    fi
    ;;
  macos)        RUST_TARGET=aarch64-apple-darwin ;;
  macos-intel)  RUST_TARGET=x86_64-apple-darwin ;;
esac

rustup target add "$RUST_TARGET" 2>/dev/null || true

# cargo-c picks up CFLAGS/SDKROOT from the environment for Apple targets.
cd "$SRC"
CARGO_TARGET_DIR="$ROOT/build/libdovi-$PLATFORM-$ARCH" \
cargo cinstall \
  --release \
  --prefix "$PREFIX" \
  --libdir lib \
  --library-type staticlib \
  --target "$RUST_TARGET" \
  -p dolby_vision

mark_stamp "$STAMP"
echo "OK: libdovi -> $PREFIX"
