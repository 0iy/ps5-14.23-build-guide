#!/bin/bash
# fix-crt1.sh — Build crt1.o from SDK source with clang-18 and install it.
#
# Usage: ./fix-crt1.sh /path/to/ps5-payload-sdk
#
# The PS5 Payload SDK v0.50 release ZIP ships a crt1.o built with clang 22
# whose __kernel_init (2920 bytes) fails on firmware 14.23.
# This script builds crt1.o from the SDK source with clang 18 (~3830 bytes)
# and installs it into the SDK's target/lib/ directory.
set -euo pipefail

sdk=${1:?Usage: $0 /path/to/ps5-payload-sdk}
sdk=$(cd "$sdk" && pwd)

if [ ! -f "$sdk/toolchain/prospero.mk" ]; then
    echo "ERROR: $sdk does not look like a PS5 Payload SDK (no toolchain/prospero.mk)"
    exit 1
fi

# Check for clang-18
if ! command -v clang-18 &>/dev/null; then
    echo "ERROR: clang-18 not found. Install with: sudo apt-get install clang-18 lld-18"
    exit 1
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

echo "[1/4] Cloning SDK source..."
git clone --depth=1 https://github.com/ps5-payload-dev/sdk.git "$tmpdir/sdk-src" 2>&1 | tail -1

echo "[2/4] Building crt1.o with clang-18..."
make -C "$tmpdir/sdk-src/crt" install DESTDIR="$tmpdir/out" 2>&1 | tail -3

crt1="$tmpdir/out/user/homebrew/lib/crt1.o"
if [ ! -f "$crt1" ]; then
    echo "ERROR: crt1.o was not built"
    exit 1
fi

echo "[3/4] Verifying __kernel_init size..."
size=$(readelf -s "$crt1" 2>/dev/null | awk '/__kernel_init/{print $3}')
echo "  __kernel_init = $size bytes"

if [ "$size" -lt 3000 ]; then
    echo "WARNING: __kernel_init is smaller than expected ($size < 3000)"
    echo "  The fix may not work. Check that clang-18 was used."
fi

echo "[4/4] Installing into SDK..."
target="$sdk/target/lib/crt1.o"
if [ -f "$target" ]; then
    cp "$target" "$target.bak"
    echo "  Backed up original to crt1.o.bak"
fi
cp "$crt1" "$target"
echo "  Installed: $(wc -c < "$target") bytes"

echo ""
echo "Done. Rebuild your payloads to pick up the fixed crt1.o."
echo "Verify with: readelf -s your-payload.elf | grep __kernel_init"
