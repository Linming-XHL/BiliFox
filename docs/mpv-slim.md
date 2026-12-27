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

The workflow produces experimental artifacts only. Default builds still use
the pinned vendor library until native tests, feature parity, package sizing
and the BiliFox three-platform build are validated. Emulator software
decoding is not a proof of real hardware or high-refresh-rate performance.
