#!/usr/bin/env bash
set -euo pipefail
artifact="${1:?candidate artifact directory}"
toolchain="$ANDROID_HOME/ndk/29.0.14206865/toolchains/llvm/prebuilt/linux-x86_64/bin"
work="$(mktemp -d)"
server_pid=
cleanup() {
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
    adb reverse --remove tcp:19443 || true
    adb reverse --remove tcp:19444 || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT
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
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'testsrc2=size=320x180:rate=60:duration=1.25' -c:v libx264 -pix_fmt yuv420p -an -movflags +faststart "$work/video.mp4"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'sine=frequency=1000:duration=1.25' -c:a aac "$work/audio.m4a"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'sine=frequency=1000:duration=1.25' -c:a flac "$work/audio.flac"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'sine=frequency=1000:duration=1.25' -c:a libopus "$work/audio-opus.mka"
# A deterministic local TLS fixture: a trusted localhost certificate, an
# unrelated CA, and a same-CA certificate for the wrong DNS hostname.
# No public network or real third-party media is used.
mkdir -p "$work/https/public"
cp "$work/video.mp4" "$work/https/public/video.mp4"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
  -keyout "$work/https/ca.key" -out "$work/https/ca.pem" \
  -subj /CN=BiliFox-ci-root -addext basicConstraints=critical,CA:TRUE \
  -addext keyUsage=critical,keyCertSign,cRLSign
openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
  -keyout "$work/https/unrelated.key" -out "$work/https/unrelated.pem" \
  -subj /CN=BiliFox-ci-unrelated-root -addext basicConstraints=critical,CA:TRUE \
  -addext keyUsage=critical,keyCertSign,cRLSign
for host in localhost wrong.invalid; do
  openssl req -newkey rsa:2048 -nodes -keyout "$work/https/$host.key" \
    -out "$work/https/$host.csr" -subj "/CN=$host"
  printf 'subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\n' "$host" > "$work/https/$host.ext"
  openssl x509 -req -in "$work/https/$host.csr" -CA "$work/https/ca.pem" \
    -CAkey "$work/https/ca.key" -CAcreateserial -days 1 \
    -extfile "$work/https/$host.ext" -out "$work/https/$host.pem"
done
remote=/data/local/tmp/bilifox-mpv-smoke
adb shell "mkdir -p $remote"
adb shell "mkdir -p $remote/https $remote/baseline $remote/candidate"
for item in "$work"/smoke "$work"/*.mkv "$work"/*.mp4 "$work"/*.m4a "$work"/*.flac "$work"/*.mka; do
  adb push "$item" "$remote/"
done
adb push "$work/baseline/libmpv.so" "$remote/baseline/libmpv.so"
adb push "$work/candidate/libmpv.so" "$remote/candidate/libmpv.so"
adb push "$work/https/ca.pem" "$remote/https/ca.pem"
adb push "$work/https/unrelated.pem" "$remote/https/unrelated.pem"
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
  adb shell "$export_cmd && ./smoke video.mp4 1 0 append"
  adb shell "$export_cmd && ./smoke '$edl' 1 1 append"
done
# Playback with a known trusted root must succeed. Untrusted
# chains and mismatched names must fail with a playback error.
python3 tools/mpv/smoke_https_server.py "$work" &
server_pid=$!
for _ in {1..50}; do
  [[ -f "$work/https/ready" ]] && break
  kill -0 "$server_pid"
  sleep 0.1
done
test -f "$work/https/ready"
adb reverse tcp:19443 tcp:19443
adb reverse tcp:19444 tcp:19444
candidate_cmd="cd $remote && export LD_LIBRARY_PATH=$remote/candidate"
adb shell "$candidate_cmd && ./smoke https://localhost:19443/video.mp4 1 0 replace $remote/https/ca.pem ok 0.42.0"
adb shell "$candidate_cmd && ./smoke https://localhost:19443/video.mp4 0 0 replace $remote/https/unrelated.pem error 0.42.0"
adb shell "$candidate_cmd && ./smoke https://localhost:19444/video.mp4 0 0 replace $remote/https/ca.pem error 0.42.0"
