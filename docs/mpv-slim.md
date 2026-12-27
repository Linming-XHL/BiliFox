# BiliFox native playback library size evaluation

Keep the same libmpv public API, existing renderer/Anime4K, Android MediaCodec,
software decoders, DASH split audio/video, live streams, screenshot/WebP encoder,
audio normalization, and currently supported ABIs. Do not reduce the feature set
or CPU instruction baseline solely to reduce package size.

## Measured baseline

Build 5733 exact release artifacts (compressed per-member ZIP counts, not
installed size):

| Platform | Native library | Installed bytes | ZIP compressed bytes |
| --- | --- | ---: | ---: |
| Android ARM64 | libmpv.so | 14,869,024 | 6,637,389 |
| Windows x64 | libmpv-2.dll | 37,981,184 | 15,883,124 |
| Windows x64 | libGLESv2.dll | 7,414,088 | 2,882,440 |
| Windows x64 | d3dcompiler_47.dll | 4,891,080 | 2,186,677 |
| Windows x64 | vk_swiftshader.dll | 4,808,008 | 1,952,382 |

Android libmpv is already stripped and the existing FFmpeg config enables
small builds. It exports 8,355 global/weak definitions, only 55 prefixed
mpv_. The JNI bridge is also required. Windows libmpv is already stripped,
and the upstream Windows build enables FFmpeg small and LTO; do not strip
the unwind metadata, Vulkan loader or software fallback arbitrarily.
Linux already uses distro-shared libmpv (the inspected tar.gz contains no
duplicate libmpv). Apple packages stay unchanged until a comparable build
and runtime test are available.

## Candidate

The Android experimental workflow checks out the exact existing upstream
builder tag 20260906 commit 8e50ecc027cd2443a3ef9b1a87991d37f1acdc41, keeps its
dependency and enabled-feature list, adds ThinLTO, restricts exported private
static-dependency symbols, preserves mpv/JNI exports, uses Android APS2
packed relocations, garbage collection, safe ICF and 16 KiB ELF alignment.
Only libmpv.so is replaced in the original SHA-256-verified ABI JARs; helpers
stay byte-identical. The candidate must reduce compressed size and preserve
public symbols, ABI and dynamic library compatibility. The x86_64 Android
emulator then tests both original and candidate for local H.264/HEVC/AV1/VP9,
AAC/FLAC/Opus (Opus in Matroska, because the pinned vendor build does not enable the Ogg demuxer) and separated video/audio playback.

The native-build and Android emulator workflow is reused by the Android job
of the normal Build workflow. Candidate artifacts are produced in the same workflow
run (with exact-source per-ABI build caching), verified using their size and SHA-256
reports, and only then wired into the pinned media-kit Gradle checkout. Every APK
must contain the exact candidate libmpv bytes; fixed release signing is unchanged.
Local Flutter builds retain the original upstream library unless the developer
runs the native build and configure scripts. To opt in locally, build each ABI via
tools/mpv/build_android.sh with outputs in <dir>/slim-mpv-<abi>, then after
flutter pub get run python3 tools/mpv/configure_android.py configure <dir>.
Do not commit the generated native libraries or the patched Pub cache. Emulator software
decoding is not a proof of real hardware or high-refresh-rate performance.

## Native A/B observations

The first completed three-ABI comparison produced the following exact sizes
(compressed using a common zlib level, independent of APK metadata):

| ABI | Original libmpv bytes | Candidate bytes | Original compressed | Candidate compressed |
| --- | ---: | ---: | ---: | ---: |
| arm64-v8a | 14,869,024 | 13,489,824 | 6,619,326 | 6,255,117 |
| armeabi-v7a | 13,622,784 | 12,952,084 | 6,315,110 | 6,067,821 |
| x86_64 | 17,956,824 | 16,714,448 | 7,302,746 | 7,017,487 |

All 59 public libmpv and JNI symbols survived. [Android emulator A/B run](https://github.com/Linming-XHL/BiliFox/actions/runs/52053921442)
completed H.264, HEVC, AV1, VP9, AAC, FLAC, Opus/Matroska and EDL split
audio/video for both versions (eight playback fixtures each). Hardware
decoding, exact device frame pacing and real-device CPU/GPU performance
still require physical hardware measurements.
