#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
abi="${1:?Android ABI required}"
output="$(realpath -m "${2:?output directory required}")"
case "$abi" in
 arm64-v8a) arch=arm64; sha=98df6410375cc7a4be7e6eff56f9ccd88fa52678973cc23bcf7e934ab8c8682d ;;
 armeabi-v7a) arch=armv7l; sha=75ba2199848cd6224817320ddfabb7d7ea48fb4cfb1721b0090043d5a8a38602 ;;
 x86_64) arch=x86_64; sha=1caa6198de22808bd7f10fcff2923f5eb174cc42ef24569aeafb98c6597457a4 ;;
 *) echo "Unsupported ABI: $abi" >&2; exit 2 ;;
esac
mkdir -p "$output"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
git init "$work/builder"
git -C "$work/builder" remote add origin https://github.com/My-Responsitories/libmpv-android-video-build.git
git -C "$work/builder" fetch --depth 1 origin 8e50ecc027cd2443a3ef9b1a87991d37f1acdc41
git -C "$work/builder" checkout --detach FETCH_HEAD
test "$(git -C "$work/builder" rev-parse HEAD)" = 8e50ecc027cd2443a3ef9b1a87991d37f1acdc41
python3 "$root/android_profile.py" prepare "$work/builder"
cd "$work/builder/buildscripts"
mkdir -p sdk/bin
ln -s "${ANDROID_HOME:?Android SDK required}" sdk/android-sdk-linux
test -x "$ANDROID_HOME/ndk/29.0.14206865/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-ar"
bash ./include/download-deps.sh
python3 "$root/android_profile.py" verify "$work/builder"
bash ./patch.sh
cp flavors/default.sh scripts/ffmpeg.sh
# Compare against the same mpv release built with the original vendor flags.
# Reuse all unchanged dependency builds for the optimized second pass.
bash ./build.sh --arch "$arch"
cp "$PWD/prefix/$abi/lib/libmpv.so" "$work/reference-libmpv-0.42.so"
python3 "$root/android_profile.py" optimize "$work/builder"
cp flavors/default.sh scripts/ffmpeg.sh
bash ./build.sh --arch "$arch" --clean --no-deps ffmpeg
bash ./build.sh --arch "$arch" --clean --no-deps mpv
optimized="$PWD/prefix/$abi/lib/libmpv.so"
test -s "$optimized"
curl --fail --retry 3 -L "https://github.com/My-Responsitories/libmpv-android-video-build/releases/download/20260906/default-$abi.jar" -o "$work/original.jar"
echo "$sha  $work/original.jar" | sha256sum --check
python3 "$root/verify_android.py" "$work/original.jar" "$work/reference-libmpv-0.42.so" "$optimized" "$output/default-$abi.jar" "$abi"
cp "$optimized" "$output/libmpv.so"
cp -r deps/mpv/include/mpv "$output/"
find deps -mindepth 1 -maxdepth 1 -type d -exec sh -c 'git -C "$1" rev-parse HEAD 2>/dev/null && basename "$1" || true' sh {} \; > "$output/source-revisions.txt"
