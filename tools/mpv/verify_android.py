#!/usr/bin/env python3
"""Check the upgraded library against both the old vendor and same-version reference."""
from pathlib import Path
import hashlib, json, re, subprocess, sys, zipfile, zlib
from android_profile import MPV_REVISION, LIBPLACEBO_REVISION, FFMPEG_REVISION

def elf(path: Path, *args: str) -> str:
    return subprocess.check_output(["readelf", *args, str(path)], text=True)

def exports(path: Path) -> set[str]:
    result = set()
    for row in elf(path, "--dyn-syms", "--wide").splitlines():
        fields = row.split()
        if len(fields) >= 8 and fields[0].endswith(":") and fields[4] in ("GLOBAL", "WEAK") and fields[6] != "UND":
            result.add(fields[7].split("@", 1)[0])
    return result

def signature(path: Path) -> dict:
    header = elf(path, "-hW")
    fields = dict(re.findall(r"^\s*(Class|Data|Machine|Type):\s*(.+)$", header, re.M))
    dynamic = elf(path, "-dW")
    fields["needs"] = sorted(re.findall(r"\(NEEDED\).*?\[(.*?)\]", dynamic))
    fields["soname"] = re.findall(r"\(SONAME\).*?\[(.*?)\]", dynamic)
    return fields

def verify(original_jar: Path, reference: Path, optimized: Path, output: Path, abi: str) -> dict:
    member = f"lib/{abi}/libmpv.so"
    baseline = output.parent / "baseline-libmpv.so"
    with zipfile.ZipFile(original_jar) as original:
        baseline.write_bytes(original.read(member))
        old, ref, new = baseline.read_bytes(), reference.read_bytes(), optimized.read_bytes()
        old_sig, ref_sig, new_sig = signature(baseline), signature(reference), signature(optimized)
        # A new DT_NEEDED would require an additional bundled library.
        if {k:v for k,v in old_sig.items() if k != "needs"} != {k:v for k,v in new_sig.items() if k != "needs"} or set(new_sig["needs"]) - set(old_sig["needs"]):
            raise SystemExit(f"ELF ABI/dependencies changed: {old_sig} -> {new_sig}")
        if {k:v for k,v in ref_sig.items() if k != "needs"} != {k:v for k,v in new_sig.items() if k != "needs"} or set(new_sig["needs"]) - set(ref_sig["needs"]):
            raise SystemExit(f"Same-version ELF ABI/dependencies changed: {ref_sig} -> {new_sig}")
        old_exports, ref_exports, new_exports = exports(baseline), exports(reference), exports(optimized)
        required = {s for s in old_exports | ref_exports if s.startswith(("mpv_", "av_jni_", "JNI_On", "Java_"))}
        if not {"mpv_create", "mpv_initialize", "mpv_lavc_set_java_vm"} <= required:
            raise SystemExit("Invalid baseline mpv symbols")
        missing = required - new_exports
        if missing:
            raise SystemExit(f"Public libmpv or JNI exports missing: {sorted(missing)}")
        loads = [line.split() for line in elf(optimized, "-lW").splitlines() if line.lstrip().startswith("LOAD ")]
        if not loads or any(int(line[-1], 16) < 16384 for line in loads):
            raise SystemExit("Missing 16 KiB ELF alignment")
        old_deflate, ref_deflate, new_deflate = (len(zlib.compress(v, 9)) for v in (old, ref, new))
        if new_deflate >= ref_deflate:
            raise SystemExit(f"No same-version compressed size reduction: {ref_deflate} -> {new_deflate}")
        with zipfile.ZipFile(output, "w") as candidate:
            for info in original.infolist():
                data = new if info.filename == member else original.read(info.filename)
                candidate.writestr(info, data)
    with zipfile.ZipFile(original_jar) as oldzip, zipfile.ZipFile(output) as newzip:
        if oldzip.namelist() != newzip.namelist() or newzip.testzip() is not None:
            raise SystemExit("Generated JAR contents invalid")
        assert all(oldzip.read(k) == newzip.read(k) for k in oldzip.namelist() if k != member)
    result = {"abi":abi,
        "mpv_revision": MPV_REVISION, "libplacebo_revision": LIBPLACEBO_REVISION,
        "ffmpeg_revision": FFMPEG_REVISION,
        "before_bytes":len(old),"reference_bytes":len(ref),"after_bytes":len(new),
        "before_deflate_bytes":old_deflate,"reference_deflate_bytes":ref_deflate,"after_deflate_bytes":new_deflate,
        "before_exports":len(old_exports),"after_exports":len(new_exports),
        "required_exports":len(required),
        "before_jar_bytes":original_jar.stat().st_size,"after_jar_bytes":output.stat().st_size,
        "candidate_jar_sha256":hashlib.sha256(output.read_bytes()).hexdigest()}
    print(json.dumps(result, indent=2))
    return result

if __name__ == "__main__":
    original, reference, binary, dest, abi = sys.argv[1:]
    output = Path(dest)
    report = verify(Path(original), Path(reference), Path(binary), output, abi)
    (output.parent / "size-report.json").write_text(json.dumps(report, indent=2) + "\n")
