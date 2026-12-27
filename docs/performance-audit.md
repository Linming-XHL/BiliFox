# Global performance and package audit

Baseline: `d36e6ea0b1b1cae349ed65b10130a035ffa3f721` (Build 5733). Goal: preserve all supported features, image and video quality, codec/ABI support, signing, and settings. Do not infer whole-device gains from isolated tests.

## Runtime hot paths

- Offline network download: use stream-consumer backpressure instead of unbounded asynchronous sink adds. Same 16 MiB synthetic slow sink (256 × 64 KiB, 2 ms per chunk): peak in-flight payload 256 → 1 chunk; identical bytes/checksum. Loopback HTTPS with the pinned Dio version validated fresh download, Range resume and pause. Actual device RSS/throughput still require testing.
- Offline library: build temporary maps per refresh, preserving first group, episode order, cover selection and duplicate entry order. 120 deterministic mixed-input differential cases matched the old code; synthetic 5,000-item Dart AOT medians 53–67 ms → 1.3–1.5 ms.
- Dafeiyu: read only the requested MID in stored lists/history and defer full blocked-name construction until needed. No change to storage/membership, matching rules or precedence; synthetic 2,000-entry/400-query AOT benchmark 382.3 ms → 0.065 ms (in-memory box, function only).
- Seek preview: index the timestamp count once (binary search), bound decoded atlas cache to 48 MiB/6 entries, share in-flight loads, clone ownership across eviction and invalidate stale callbacks. 20,000 randomized seeks against previous predicate matched; synthetic 10,000 timestamps 3,087,366 µs → 4,341 µs total. Retain full-resolution atlases and rendering behavior. Estimate excludes active image handles and pending decodes.
- Wrapping Sliver: reuse ordered sibling cursor during measuring/placement, preserve chip positions and restore initial child following a jump. Search and blacklist UI semantics unchanged.

## Package changes

Deduplicate three byte-identical brand images while retaining all references, native launch icons, tray icons and launcher generator configuration. Android native splash resources convert to lossless WebP without changing drawable names, five densities or dimensions. All five RGB images match pixel-for-pixel. Android resource payload reduction 388,064 B; Linux/macOS duplicate resources reduction 253,734 B. Windows portable ZIP retains normal Deflate, falls back to original Compress-Archive if 7-Zip is unavailable. Linux tar.gz uses gzip -9; RPM uses standard xz payload. No codec/native library/ABI/security/signing changes.

Recompression of unchanged Build 5733 content (not yet the final new build):

| Package | Baseline bytes | Recompressed bytes | Savings |
| --- | ---: | ---: | ---: |
| Windows portable ZIP | 49,096,607 | 46,195,736 | 5.91% |
| Linux tar.gz | 22,242,838 | 22,058,525 | 0.83% |
| Linux RPM cpio **payload only** | 22,132,741 | 16,403,148 | 25.89% |

Windows 100/100 extracted file SHA-256 matched; tar and decompressed RPM payload matched. New release artifacts may differ due to code changes/compiler output; compare exact signed/package build outputs against baseline. CI should run the full regression suite and actual Android (all 3 ABIs), Windows x64 and Linux x64 build/package checks; do not claim hardware playback/FPS or UI frame time until real device measurements are available.
