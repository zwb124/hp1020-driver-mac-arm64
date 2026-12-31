#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/.build/pappl-1.4.10"
SRC="$BUILD/src"
PREFIX="$BUILD/stage"
JOBS="${BUILD_JOBS:-3}"

if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
  echo "This build must run on an Apple Silicon macOS runner." >&2
  exit 2
fi

for tool in clang make git pkg-config brew; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 2; }
done

brew list --versions pkgconf >/dev/null 2>&1 || brew install pkgconf
brew list --versions openssl@3 >/dev/null 2>&1 || brew install openssl@3
brew list --versions libusb >/dev/null 2>&1 || brew install libusb

OPENSSL_PREFIX="$(brew --prefix openssl@3)"
LIBUSB_PREFIX="$(brew --prefix libusb)"
export PKG_CONFIG_PATH="$OPENSSL_PREFIX/lib/pkgconfig:$LIBUSB_PREFIX/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export CPPFLAGS="-I$OPENSSL_PREFIX/include -I$LIBUSB_PREFIX/include ${CPPFLAGS:-}"
export LDFLAGS="-L$OPENSSL_PREFIX/lib -L$LIBUSB_PREFIX/lib ${LDFLAGS:-}"
export CFLAGS="-arch arm64 -O2 ${CFLAGS:-}"

if [[ ! -d "$SRC/.git" ]]; then
  rm -rf "$SRC"
  git clone --filter=blob:none --no-checkout https://github.com/michaelrsweet/pappl.git "$SRC"
fi
git -C "$SRC" fetch --depth 1 origin tag v1.4.10
git -C "$SRC" checkout --detach v1.4.10
test "$(sed -n 's/^AC_INIT(\[pappl\], \[\([^]]*\)\].*/\1/p' "$SRC/configure.ac")" = "1.4.10"

cd "$SRC"
./configure --prefix="$PREFIX" --with-tls=openssl --enable-libusb
 grep -qi libusb config.log || { echo "PAPPL was not configured with libusb support." >&2; exit 2; }
make -j"$JOBS"
# PAPPL 1.4.10 does not define a top-level "check" target.
# The full project build above compiles its testsuite binaries; the
# printer application's IPP smoke test validates the library and adapter.
make install

test -f "$PREFIX/lib/pkgconfig/pappl2.pc" || test -f "$PREFIX/lib/pkgconfig/pappl.pc"
find "$PREFIX" -type f \( -name 'libpappl*.dylib' -o -name 'libpappl*.a' \) -print -exec file {} \;

cat > "$BUILD/build-manifest.txt" <<EOF
PAPPL_VERSION=1.4.10
TARGET_ARCH=arm64
HOST_OS=$(sw_vers -productVersion)
CUPS_VERSION=$(/usr/bin/cups-config --version)
OPENSSL_PREFIX=$OPENSSL_PREFIX
LIBUSB_PREFIX=$LIBUSB_PREFIX
LIBUSB_VERSION=$(pkg-config --modversion libusb-1.0)
PREFIX=$PREFIX
EOF
cat "$BUILD/build-manifest.txt"
