#!/usr/bin/env python3
"""Select the current run's verified candidate JARs in the resolved Gradle plugin."""
from pathlib import Path
from urllib.parse import urljoin, urlparse, unquote
import hashlib
import json
import re
import subprocess
import sys
import zipfile
from android_profile import MPV_REVISION, LIBPLACEBO_REVISION, FFMPEG_REVISION

ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")
PLUGIN = "media_kit_libs_android_video"
REVISION = "73771ec38176be2d984a3049c28177bce23b54a0"
GRADLE = "libs/android/media_kit_libs_android_video/android/build.gradle"
VENDOR = "https://github.com/My-Responsitories/libmpv-android-video-build/releases/download/20260906/"
ORIGINAL_SHA = {
    "arm64-v8a": "98df6410375cc7a4be7e6eff56f9ccd88fa52678973cc23bcf7e934ab8c8682d",
    "armeabi-v7a": "75ba2199848cd6224817320ddfabb7d7ea48fb4cfb1721b0090043d5a8a38602",
    "x86_64": "1caa6198de22808bd7f10fcff2923f5eb174cc42ef24569aeafb98c6597457a4",
}

def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def candidates(directory: Path) -> dict:
    selected = {}
    for abi in ABIS:
        folder = directory / f"slim-mpv-{abi}"
        report = json.loads((folder / "size-report.json").read_text())
        jar = folder / f"default-{abi}.jar"
        candidate = (folder / "libmpv.so").read_bytes()
        if (report["abi"] != abi or report["required_exports"] < 55 or
                report.get("mpv_revision") != MPV_REVISION or
                report.get("libplacebo_revision") != LIBPLACEBO_REVISION or
                report.get("ffmpeg_revision") != FFMPEG_REVISION or
                report["after_deflate_bytes"] >= report["reference_deflate_bytes"] or
                report["after_bytes"] != len(candidate) or
                report["after_jar_bytes"] != jar.stat().st_size or
                report["candidate_jar_sha256"] != sha(jar.read_bytes())):
            raise SystemExit(f"Invalid native size/integrity report for {abi}")
        with zipfile.ZipFile(jar) as z:
            if z.testzip() is not None or z.read(f"lib/{abi}/libmpv.so") != candidate:
                raise SystemExit(f"Invalid native candidate JAR for {abi}")
        selected[abi] = (jar.resolve(), report["candidate_jar_sha256"], sha(candidate))
        print(f"{abi}: candidate raw {len(candidate):,} bytes, SHA-256 {sha(candidate)}")
    return selected

def plugin_gradle(project: Path) -> Path:
    config = project / ".dart_tool/package_config.json"
    package = next(p for p in json.loads(config.read_text())["packages"] if p["name"] == PLUGIN)
    uri = urlparse(urljoin(config.resolve().as_uri(), package["rootUri"]))
    if uri.scheme != "file":
        raise SystemExit("Expected local Flutter git checkout")
    root = Path(unquote(uri.path))
    repo = Path(subprocess.check_output(["git", "-C", str(root), "rev-parse", "--show-toplevel"], text=True).strip())
    revision = subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip()
    if revision != REVISION or (repo / GRADLE).resolve() != (root / "android/build.gradle").resolve():
        raise SystemExit(f"Unexpected {PLUGIN} revision or location: {revision}")
    return repo / GRADLE

def patch_gradle(gradle: Path, selected: dict) -> None:
    original = subprocess.check_output(["git", "-C", str(gradle.parent), "show", f"HEAD:{GRADLE}"], text=True)
    current = gradle.read_text()
    if current != original and "// BiliFox verified native profile" not in current:
        raise SystemExit("Refusing to overwrite an unrelated Gradle modification")
    patched = original
    for abi, (jar, digest, _) in selected.items():
        url = VENDOR + jar.name
        if patched.count(url) != 1 or patched.count(ORIGINAL_SHA[abi]) != 1:
            raise SystemExit(f"Expected upstream native library entry missing for {abi}")
        # file URI contains no Groovy-interpolated path characters.
        patched = patched.replace(url, jar.as_uri()).replace(ORIGINAL_SHA[abi], digest)
    gradle.write_text("// BiliFox verified native profile\n" + patched)
    print("Configured only SHA-verified local native JARs in pinned media-kit")

def verify_apks(directory: Path, selected: dict, apk_dir: Path) -> None:
    for abi, (_, _, native_sha) in selected.items():
        path = apk_dir / f"app-{abi}-release.apk"
        with zipfile.ZipFile(path) as z:
            member = f"lib/{abi}/libmpv.so"
            actual = sha(z.read(member))
            if actual != native_sha:
                raise SystemExit(f"APK did not package the verified mpv for {abi}: {actual} != {native_sha}")
            print(f"{path.name}: {z.getinfo(member).file_size:,} native bytes, mpv SHA-256 {actual}")

if __name__ == "__main__":
    action, folder = sys.argv[1:3]
    directory = Path(folder)
    selected = candidates(directory)
    if action == "configure":
        patch_gradle(plugin_gradle(Path.cwd()), selected)
    elif action == "verify-apks":
        verify_apks(directory, selected, Path(sys.argv[3]))
    else:
        raise SystemExit("Expected configure or verify-apks")
