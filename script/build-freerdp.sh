#!/bin/bash
# Builds OpenSSL and FreeRDP as static arm64 libraries for macOS 26 and packages them as
# Vendor/FreeRDP/FreeRDP.xcframework (one static library plus headers), which the
# FarscreenRDP Swift package links. Also builds FreeRDP's sample server (test only, never
# shipped) into Vendor/FreeRDP/test-server/ for the RDP integration tests.
#
# Usage: script/build-freerdp.sh [--clean]
# Heavy: run it through the shared build slot. Takes 5 to 15 minutes.
set -euo pipefail

OPENSSL_VERSION="3.5.9"
FREERDP_VERSION="3.33.1"
MIN_MACOS="26.0"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Packages/FarscreenKit/Vendor"
WORK="$HOME/Library/Caches/Farscreen-vendor-build"
PREFIX="$WORK/prefix"
JOBS="$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || echo 6)"

[ "${1:-}" = "--clean" ] && rm -rf "$WORK"
mkdir -p "$WORK" "$PREFIX"
export MACOSX_DEPLOYMENT_TARGET="$MIN_MACOS"

# OpenSSL (Apache 2.0)
if [ ! -f "$PREFIX/lib/libcrypto.a" ]; then
  cd "$WORK"
  [ -d "openssl-$OPENSSL_VERSION" ] || git clone -q --depth 1 --branch "openssl-$OPENSSL_VERSION" https://github.com/openssl/openssl "openssl-$OPENSSL_VERSION"
  cd "openssl-$OPENSSL_VERSION"
  ./Configure darwin64-arm64-cc no-shared no-tests no-docs no-apps no-module no-engine \
    --prefix="$PREFIX" --openssldir=/private/etc/ssl --libdir=lib "-mmacosx-version-min=$MIN_MACOS"
  make -j"$JOBS" build_libs >/dev/null
  make install_dev >/dev/null
fi

# FreeRDP (Apache 2.0)
cd "$WORK"
[ -d "FreeRDP-$FREERDP_VERSION" ] || git clone -q --depth 1 --branch "$FREERDP_VERSION" https://github.com/FreeRDP/FreeRDP "FreeRDP-$FREERDP_VERSION"
python3 "$ROOT/script/patches/sample-server-nla.py" "FreeRDP-$FREERDP_VERSION/server/Sample/sfreerdp.c"
rm -rf "$WORK/freerdp-build"
cmake -S "FreeRDP-$FREERDP_VERSION" -B "$WORK/freerdp-build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_MACOS" \
  -DBUILD_SHARED_LIBS=OFF \
  -DBUILD_TESTING=OFF \
  -DWITH_LIBRARY_VERSIONING=OFF \
  -DWITH_MANPAGES=OFF \
  -DWITH_CLIENT=ON -DWITH_CLIENT_COMMON=ON -DWITH_CLIENT_CHANNELS=ON \
  -DWITH_CLIENT_MAC=OFF -DWITH_CLIENT_SDL=OFF -DWITH_CLIENT_SDL2=OFF -DWITH_CLIENT_SDL3=OFF \
  -DWITH_X11=OFF -DWITH_WAYLAND=OFF \
  -DWITH_SERVER=ON -DWITH_SAMPLE=ON -DWITH_SERVER_CHANNELS=ON -DWITH_SHADOW=OFF -DWITH_PROXY=OFF \
  -DWITH_PLATFORM_SERVER=OFF -DWITH_PROXY_MODULES=OFF \
  -DWITH_CHANNELS=ON \
  -DWITH_FFMPEG=OFF -DWITH_SWSCALE=OFF -DWITH_DSP_FFMPEG=OFF -DWITH_OPENH264=OFF -DWITH_VIDEO_FFMPEG=OFF \
  -DWITH_CAIRO=OFF -DWITH_JPEG=OFF -DWITH_CUPS=OFF -DWITH_PCSC=OFF -DWITH_KRB5=OFF \
  -DWITH_FUSE=OFF -DWITH_AAD=OFF -DWITH_JSON_DISABLED=ON -DWITH_WEBVIEW=OFF -DWITH_URIPARSER=OFF \
  -DWITH_PULSE=OFF -DWITH_OSS=OFF -DWITH_ALSA=OFF -DWITH_MACAUDIO=ON -DWITH_SOXR=OFF -DWITH_FAAC=OFF -DWITH_FAAD2=OFF \
  -DWITH_LAME=OFF -DWITH_OPUS=OFF -DWITH_GSM=OFF -DWITH_PKCS11=OFF -DWITH_SMARTCARD_EMULATE=OFF \
  -DWITH_SSO_MIB=OFF -DWITH_FREERDP_DEPRECATED_COMMANDLINE=OFF -DWITH_BINARY_VERSIONING=OFF \
  -DWITH_INTERNAL_RC4=ON -DWITH_INTERNAL_MD4=ON -DWITH_INTERNAL_MD5=ON \
  -DWITH_SIMD=ON -DWITH_NEON=ON \
  -DCHANNEL_URBDRC=OFF -DCHANNEL_RDPEAR=OFF -DCHANNEL_TSMF=OFF -DCHANNEL_PRINTER=OFF -DCHANNEL_SMARTCARD=OFF \
  -DCHANNEL_SERIAL=OFF -DCHANNEL_PARALLEL=OFF -DCHANNEL_DRIVE=OFF -DCHANNEL_AUDIN=OFF \
  -DCHANNEL_VIDEO=OFF -DCHANNEL_GEOMETRY=OFF -DCHANNEL_LOCATION=OFF -DCHANNEL_RDPECAM=OFF \
  -DCHANNEL_TSMF_CLIENT=OFF \
  -DOPENSSL_ROOT_DIR="$PREFIX" -DOPENSSL_USE_STATIC_LIBS=TRUE \
  -DCMAKE_PREFIX_PATH="$PREFIX" \
  > "$WORK/cmake-configure.log" 2>&1 || { tail -50 "$WORK/cmake-configure.log"; exit 1; }
cmake --build "$WORK/freerdp-build" -j "$JOBS" > "$WORK/cmake-build.log" 2>&1 || { grep -n "error" "$WORK/cmake-build.log" | head -40; exit 1; }
cmake --install "$WORK/freerdp-build" > "$WORK/cmake-install.log" 2>&1

# One static library with everything the client needs.
STAGE="$WORK/stage"
rm -rf "$STAGE"; mkdir -p "$STAGE/Headers"
CLIENT_LIBS=()
for l in "$PREFIX"/lib/libfreerdp-client.a "$PREFIX"/lib/libfreerdp.a "$PREFIX"/lib/libwinpr.a "$PREFIX"/lib/libssl.a "$PREFIX"/lib/libcrypto.a; do
  [ -f "$l" ] && CLIENT_LIBS+=("$l")
done
# Static channel plugins are separate archives in some FreeRDP versions.
while IFS= read -r l; do CLIENT_LIBS+=("$l"); done < <(find "$WORK/freerdp-build/channels" -name 'lib*-common.a' | grep -v -e server | sort)
libtool -static -no_warning_for_no_symbols -o "$STAGE/libFreeRDP.a" "${CLIENT_LIBS[@]}"
strip -S "$STAGE/libFreeRDP.a" 2>/dev/null || true
cp -R "$PREFIX/include/freerdp3/freerdp" "$STAGE/Headers/"
cp -R "$PREFIX/include/winpr3/winpr" "$STAGE/Headers/"
cp -R "$PREFIX/include/openssl" "$STAGE/Headers/" 2>/dev/null || true

rm -rf "$OUT/FreeRDP.xcframework"
mkdir -p "$OUT"
xcodebuild -create-xcframework -library "$STAGE/libFreeRDP.a" -headers "$STAGE/Headers" -output "$OUT/FreeRDP.xcframework" >/dev/null

# Test-only sample server.
mkdir -p "$ROOT/Tools/rdp-test-server"
SAMPLE="$(find "$WORK/freerdp-build" -type f -name 'sfreerdp-server' | head -1)"
[ -n "$SAMPLE" ] && cp "$SAMPLE" "$ROOT/Tools/rdp-test-server/sfreerdp-server"
cp "$WORK/freerdp-build/winpr/tools/hash-cli/winpr-hash" "$ROOT/Tools/rdp-test-server/winpr-hash"

cat > "$OUT/FREERDP-VERSIONS" <<V
FreeRDP $FREERDP_VERSION (Apache 2.0) https://github.com/FreeRDP/FreeRDP
OpenSSL $OPENSSL_VERSION (Apache 2.0) https://github.com/openssl/openssl
Built by script/build-freerdp.sh for arm64, macOS $MIN_MACOS.
V
echo "FreeRDP.xcframework ready in $OUT"
ls -la "$OUT/FreeRDP.xcframework/macos-arm64"
