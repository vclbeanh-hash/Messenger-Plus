#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
out="$root/.voice-deps"
mkdir -p "$out/lib" "$out/include" "$out/licenses" "$work/world-objects"
curl --fail --location --retry 2 https://downloads.xiph.org/releases/opus/opus-1.5.2.tar.gz -o "$work/opus.tar.gz"
tar -xzf "$work/opus.tar.gz" -C "$work"
cmake -S "$work/opus-1.5.2" -B "$work/opus-build" -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.1 -DCMAKE_BUILD_TYPE=Release -DOPUS_BUILD_SHARED_LIBRARY=OFF -DOPUS_BUILD_TESTING=OFF -DOPUS_BUILD_PROGRAMS=OFF -DBUILD_SHARED_LIBS=OFF -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
cmake --build "$work/opus-build" --config Release --parallel 4
cp "$work/opus-build/libopus.a" "$out/lib/"
cp "$work/opus-1.5.2/include/"*.h "$out/include/"
cp "$work/opus-1.5.2/COPYING" "$out/licenses/OPUS-LICENSE.txt"
git clone --quiet https://github.com/mmorise/World.git "$work/world"
git -C "$work/world" checkout --quiet 13afdd6df75efb85c0c90ab15a3e65014fffd04c
src="$root/src/Features/Media/LEMWorld.cpp"
clang++ -std=c++17 -O2 -DLEM_WORLD_TEST -I"$work/world/src" "$src" "$work/world/src/"*.cpp -o "$work/world-test"
say -o "$work/fixture.aiff" "This is a synthetic voice effect test."
afconvert -f WAVE -d LEI16@16000 -c 1 "$work/fixture.aiff" "$work/fixture.wav"
python3 - "$work/fixture.wav" "$work/fixture.f32" <<'PY'
import wave, array, sys
with wave.open(sys.argv[1]) as w:
    assert w.getframerate() == 16000 and w.getnchannels() == 1 and w.getsampwidth() == 2
    x = array.array("h", w.readframes(w.getnframes()))
with open(sys.argv[2], "wb") as f:
    f.write(array.array("f", (v/32768 for v in x)).tobytes())
PY
"$work/world-test" "$work/fixture.f32"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
for f in "$work/world/src/"*.cpp "$src"; do
    xcrun --sdk iphoneos clang++ -target arm64-apple-ios15.1 -isysroot "$sdk" -std=c++17 -O2 -I"$work/world/src" -c "$f" -o "$work/world-objects/$(basename "$f").o"
done
xcrun --sdk iphoneos libtool -static -o "$out/lib/liblemworld.a" "$work/world-objects/"*.o
cp "$work/world/LICENSE.txt" "$out/licenses/WORLD-LICENSE.txt"
xcrun lipo "$out/lib/libopus.a" -verify_arch arm64
xcrun lipo "$out/lib/liblemworld.a" -verify_arch arm64
