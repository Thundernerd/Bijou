#!/usr/bin/env bash
# Samsung TVs can't spawn processes, so the engine is a shared library loaded in-process.
# Built against Tizen 6.0's libc so it loads on every newer TV. Needs Go, Node and
# tool/tizen/setup.sh.
#
#   bash build-tizen-so.sh <output folder>
set -euo pipefail

TORRSERVER_TAG="MatriX.151"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:?output folder}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

TS="${TIZEN_STUDIO:-$HOME/tizen-studio}"
TOOLCHAIN="$TS/tools/arm-linux-gnueabi-gcc-9.2/bin"
SYSROOT="$TS/platforms/tizen-6.0/iot-headed/rootstraps/iot-headed-6.0-device.core"
for need in "$TOOLCHAIN/arm-linux-gnueabi-gcc" "$SYSROOT"; do
  if [ ! -e "$need" ]; then
    echo "missing: $need (tool/tizen/setup.sh installs it)"
    exit 1
  fi
done

cd "$HERE"
echo "== TorrServer $TORRSERVER_TAG"
if [ ! -d torrserver-src ]; then
  git clone --depth 1 --branch "$TORRSERVER_TAG" https://github.com/YouROK/TorrServer.git torrserver-src
  (cd torrserver-src && NODE_OPTIONS=--openssl-legacy-provider go run gen_web.go)
fi

echo "== libtorrserver.so (linux/arm, Tizen's compiler)"
# Tizen is soft-float ARM EABI (this compiler's default); GOARM=7 uses the FPU inside Go only.
export CGO_ENABLED=1 GOOS=linux GOARCH=arm GOARM=7
export CC="$TOOLCHAIN/arm-linux-gnueabi-gcc --sysroot=$SYSROOT"
export CXX="$TOOLCHAIN/arm-linux-gnueabi-g++ --sysroot=$SYSROOT"
go mod tidy
go build -buildmode=c-shared -trimpath -tags=nosqlite \
  -ldflags="-s -w -checklinkname=0 -extldflags=-Wl,-soname,libtorrserver.so" \
  -o "$OUT/libtorrserver.so" ./cshared
rm -f "$OUT/libtorrserver.h"
file "$OUT/libtorrserver.so"
ls -l "$OUT/libtorrserver.so"
