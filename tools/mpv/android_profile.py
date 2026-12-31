#!/usr/bin/env python3
"""Apply a feature-preserving Android libmpv link profile."""
from pathlib import Path
import subprocess
import sys

MPV_REVISION = "b0841e8c4d156b8403dc1876c4cbd9011eb583f3"
LIBPLACEBO_REVISION = "275f7dea27924cdd34ab2e6c20e448b6bc4fab65"
FFMPEG_REVISION = "bf1b838f2ab88b4f8fd83443325c782ea0e0f7fa"

def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"Unexpected upstream source: {path}: {old!r}")
    path.write_text(text.replace(old, new, 1))

def prepare(root: Path) -> None:
    """Upgrade the exact existing builder without changing its feature profile."""
    scripts = root / "buildscripts"
    deps = scripts / "include/depinfo.sh"
    replace_once(deps, "v_mpv=0.41.0\n", "v_mpv=0.42.0\n")
    replace_once(deps, "v_libplacebo=7.360.1\n", "v_libplacebo=7.387.0\n")
    # Keep FFmpeg 9.0.1 and the vendor defaults. libcurl and other new,
    # optional mpv backends are deliberately not added in this Android build.
    # The default flavor does not need these source repositories.
    downloader = scripts / "include/download-deps.sh"
    lines = downloader.read_text().splitlines(keepends=True)
    unused = ("[ ! -d libvpx ]", "[ ! -d libx264 ]",
              "[ ! -d fftools_ffi ]", "[ ! -d media-kit-android-helper ]",
              "[ ! -d media_kit ]")
    for prefix in unused:
        if sum(line.startswith(prefix) for line in lines) != 1:
            raise SystemExit(f"Unexpected pinned downloader: {prefix}")
    downloader.write_text("".join(line for line in lines if not line.startswith(unused)))


def verify_sources(root: Path) -> None:
    deps = root / "buildscripts/deps"
    for name, expected in (
        ("mpv", MPV_REVISION),
        ("libplacebo", LIBPLACEBO_REVISION),
        ("ffmpeg", FFMPEG_REVISION),
    ):
        actual = subprocess.check_output(
            ["git", "-C", str(deps / name), "rev-parse", "HEAD"], text=True
        ).strip()
        if actual != expected:
            raise SystemExit(f"Unexpected {name} source revision: {actual}")
        print(f"{name}: {actual}")


def optimize(root: Path) -> None:
    scripts = root / "buildscripts"
    # Compiler/linker-only changes; keep upstream codecs, filters, protocols,
    # GPU configuration and CPU instruction baseline.
    ffmpeg = scripts / "flavors/default.sh"
    replace_once(ffmpeg, "\t--enable-small \\\n", "\t--enable-small \\\n\t--enable-lto=thin \\\n")
    mpv = scripts / "scripts/mpv.sh"
    replace_once(mpv, "unset CC CXX # meson wants these unset\n",
        """unset CC CXX # meson wants these unset
cat > "$prefix_dir/bilifox-mpv.map" <<'EOF'
{
    global:
        mpv_*;
        av_jni_*;
        Java_*;
        JNI_On*;
    local: *;
};
EOF
# Preserve baseline 16 KiB page alignment and safe identical code folding.
# APS2 is supported on API 23+, below the app's API 24 minimum.
bilifox_link_args="['-Wl,-O3,--icf=safe','-Wl,-z,max-page-size=16384','-Wl,--gc-sections','-Wl,--pack-dyn-relocs=android','-Wl,--version-script=$prefix_dir/bilifox-mpv.map']"
""")
    replace_once(mpv, "\t--strip \\\n",
        '\t--strip \\\n\t-Db_lto=true -Db_lto_mode=thin \\\n\t-Dc_link_args="$bilifox_link_args" -Dcpp_link_args="$bilifox_link_args" \\\n')
if __name__ == "__main__":
    command, root = sys.argv[1:]
    {"prepare": prepare, "verify": verify_sources, "optimize": optimize}[command](Path(root))
