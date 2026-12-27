#!/usr/bin/env bash
set -euo pipefail
artifact="${1:?candidate artifact directory}"
toolchain="$ANDROID_HOME/ndk/29.0.14206865/toolchains/llvm/prebuilt/linux-x86_64/bin"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/baseline" "$work/candidate"
cp "$artifact/baseline-libmpv.so" "$work/baseline/libmpv.so"
cp "$artifact/libmpv.so" "$work/candidate/libmpv.so"
"$toolchain/x86_64-linux-android24-clang" -I"$artifact" tools/mpv/smoke.c -L"$work/candidate" -lmpv -o "$work/smoke"
# All media fixtures are synthesized locally, not sourced from content platforms.
for codec in libx264 libx265 libaom-av1 libvpx-vp9; do
  opts=()
  case "$codec" in
    libx264|libx265) opts=(-preset ultrafast) ;;
    libaom-av1) opts=(-cpu-used 8) ;;
    libvpx-vp9) opts=(-deadline realtime -cpu-used 8) ;;
  esac
  ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'testsrc2=size=320x180:rate=60:duration=1.25' \
    -c:v "$codec" "${opts[@]}" -pix_fmt yuv420p -an "$work/$codec.mkv"
done
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'testsrc2=size=320x180:rate=60:duration=1.25' -c:v libx264 -pix_fmt yuv420p -an "$work/video.mp4"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'sine=frequency=1000:duration=1.25' -c:a aac "$work/audio.m4a"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'sine=frequency=1000:duration=1.25' -c:a flac "$work/audio.flac"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'sine=frequency=1000:duration=1.25' -c:a libopus "$work/audio-opus.mka"
remote=/data/local/tmp/bilifox-mpv-smoke
adb shell "mkdir -p $remote"
adb push "$work/." "$remote/"
adb shell "chmod 755 $remote/smoke"
for profile in baseline candidate; do
  echo "Testing $profile"
  export_cmd="cd $remote && export LD_LIBRARY_PATH=$remote/$profile"
  for codec in libx264 libx265 libaom-av1 libvpx-vp9; do
    adb shell "$export_cmd && ./smoke $codec.mkv 1 0"
  done
  for file in audio.m4a audio.flac audio-opus.mka; do
    adb shell "$export_cmd && ./smoke $file 0 1"
  done
  # Separate video/audio URLs, same protocol BiliFox uses.
  video="$remote/video.mp4"; audio="$remote/audio.m4a"
  edl="edl://!no_chapters;%${#video}%$video;!new_stream;!no_chapters;%${#audio}%$audio"
  adb shell "$export_cmd && ./smoke '$edl' 1 1"
done
