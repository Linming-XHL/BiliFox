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

## mpv 0.42.0 upgrade

Keep the 20260906 builder and checksum-pinned ABI JARs as the source of the
already verified Android helpers and old playback baseline. The vendor's
20260930 release still uses mpv 0.41.0, so swapping that prebuilt download alone
would not upgrade the player. The source build now verifies these release
commits explicitly:

- mpv v0.42.0: `b0841e8c4d156b8403dc1876c4cbd9011eb583f3`
- libplacebo v7.387.0 (the new minimum): `275f7dea27924cdd34ab2e6c20e448b6bc4fab65`
- FFmpeg n9.0.1 (unchanged): `bf1b838f2ab88b4f8fd83443325c782ea0e0f7fa`

The native build compiles mpv 0.42.0 first with the existing unoptimized vendor
flags, then reuses the dependency builds while rebuilding FFmpeg and mpv with
the previously tested ThinLTO/visibility/ICF/APS2 profile. No codecs or other
existing optional components are removed. Android retains FFmpeg's existing
network backend; the optional libcurl HTTP/2/3 backend is not enabled by these
Android build flags.

The size gate compares the slim candidate with the same-version unoptimized
0.42.0 reference; the report also includes the old vendor 0.41.0 bytes. This
avoids requiring a newer release with new features to be smaller than a
different release. The old vendor JAR nevertheless remains the reference for
all required public API and JNI symbols, dependencies, ELF ABI and retained
helper bytes. Exact source revisions are included in each native report and
verified before packaging. The native cache key now identifies mpv 0.42.0.

The x86_64 emulator replays the old and new libraries against the original
fixtures, including separated audio/video; it now additionally checks the
media-kit `loadfile … append -1 start=0,end=1` convention followed by
`playlist-play-index`. Since mpv 0.42.0 defaults to TLS certificate
verification, a local HTTPS server tests playback with a trusted CA and
rejection of an unrelated CA and a same-CA certificate for the wrong hostname.
These tests use generated media and certificates only; they do not contact
Bilibili or other public media servers.

The measurements below describe the previous 0.41.0 build. Actual 0.42.0
package sizes, build results and emulator playback must be measured in CI.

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

## Android TLS trust

mpv 0.42 enables TLS verification by default. Android's existing FFmpeg
mbedTLS backend needs an explicit CA file. BiliFox exports the default
Android X.509 trust manager's accepted issuers as a PEM bundle in the private
app cache, off the UI thread; it checks the cached bundle's hash before
reuse. Video/live, audio, Live Photo and WebP conversion all pass
`tls-ca-file` and leave `tls-verify=yes`. If the trust store cannot be exported,
certificate verification remains enabled (local playback can still work).
No CA certificates are downloaded from an external service.

## Linux system libmpv discovery

Linux continues using the installed distribution library rather than
bundling an extra copy. The app first tries the existing
`LIBMPV_LIBRARY_PATH` override, then the normal loader names, the system
`ldconfig -p` cache and conventional system/multiarch library directories.
A fully versioned file such as `libmpv.so.2.6.0` can work even if an unversioned
symlink is absent. Only a compatible client API major 2 library providing the
required symbols is accepted. The renderer resolves its functions from the
same library instance as the Dart bindings, so a different fixed SONAME does
not prevent native application startup.

The Linux package build still needs libmpv development headers, but users
do not need the development package solely to supply an unversioned symlink.
If installing via AppImage or tar.gz and using a nonstandard versioned
library outside system search paths, set `LIBMPV_LIBRARY_PATH` to the absolute
path of the trusted compatible library. Avoid manually creating system
symlinks. No global library or loader cache is modified by BiliFox.

## Windows 0.42.0 native build

The official full 0.42.0 Windows libmpv DLL was inspected (159,640,576 bytes,
versus the previous 37,981,184-byte DLL). It is not a suitable drop-in for
BiliFox's lean Windows distribution. The Windows workflow instead uses a pinned
BtbN MinGW cross-build image and the previous vendor's pinned FFmpeg
codec/demuxer/parser/filter/protocol profile, mpv v0.42.0 and FFmpeg n9.0.3.
It retains the existing media-kit fork, ANGLE distribution and CPU baseline,
uses static dependencies and LTO, and adds the new libmpv rendering/network
options where available. Exact source commits, cross-image digest, library
hashes, and LGPL notices are recorded alongside the native DLL.

The workflow rejects lost public mpv exports or a raw/compressed DLL larger
than 140% of the old lean DLL, checks the packaged DLL hash, and exercises
the existing A/B playback fixtures and media-kit loadfile options on Windows.
The image registry's rolling releases may prune old digests; if the pinned
image is unavailable and a verified native cache cannot be restored, the
build fails rather than silently using a different image. Update the digest
only after reviewing the dependency versions, and rerun the same verification.
Actual new DLL and package sizes remain to be measured by CI.

iOS and macOS retain their existing mpv 0.39.0 and 0.36.0 framework pins,
respectively. The current suppliers have no tested 0.42.0 candidate matching
the layout, CPU architectures, minimum iOS 14/macOS 10.14 platform support,
and existing TLS requirements. They require a separately validated Apple
framework build rather than substituting incompatible third-party binaries.
