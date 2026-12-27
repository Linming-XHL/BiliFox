#!/usr/bin/env python3
"""Apply a feature-preserving Android libmpv link profile."""
from pathlib import Path
import sys

def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"Unexpected upstream source: {path}: {old!r}")
    path.write_text(text.replace(old, new, 1))

def apply(root: Path) -> None:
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
    # The default flavor does not need these source repositories.
    deps = scripts / "include/download-deps.sh"
    lines = deps.read_text().splitlines(keepends=True)
    unused = ("[ ! -d libvpx ]", "[ ! -d libx264 ]",
              "[ ! -d fftools_ffi ]", "[ ! -d media-kit-android-helper ]",
              "[ ! -d media_kit ]")
    for prefix in unused:
        if sum(line.startswith(prefix) for line in lines) != 1:
            raise SystemExit(f"Unexpected pinned downloader: {prefix}")
    deps.write_text("".join(line for line in lines if not line.startswith(unused)))

if __name__ == "__main__":
    apply(Path(sys.argv[1]))
