#!/usr/bin/env bash
# Usage: ./01-build-openssl.sh ios|tvos|macos
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=env.sh
source "./env.sh" "$1"

STAMP=01-openssl
if has_stamp "$STAMP"; then
  echo "skip $STAMP (already built in $PREFIX)"
  exit 0
fi

SRC="$(require_src openssl)"
BUILD="$ROOT/build/openssl-$PLATFORM-$ARCH"
rm -rf "$BUILD"
mkdir -p "$BUILD"

# Out-of-tree OpenSSL build
cd "$BUILD"

# ios64-xcrun / darwin64-arm64-cc honor CC/CFLAGS from env when set.
# For tvOS, reuse ios64-xcrun with appletvos SDKROOT/CFLAGS already exported.
CONFIG_ARGS=(
  "$OPENSSL_TARGET"
  "--prefix=$PREFIX"
  "--openssldir=$PREFIX/ssl"
  no-shared
  no-tests
  no-ui-console
  no-docs
  no-apps
)

if [[ "$PLATFORM" == "tvos" ]]; then
  # OpenSSL has no dedicated tvOS target; force sysroot via flags.
  CONFIG_ARGS+=(-DHAVE_FORK=0)
fi

"$SRC/Configure" "${CONFIG_ARGS[@]}"

make -j"$JOBS"
make install_sw

mark_stamp "$STAMP"
echo "OK: openssl -> $PREFIX"
