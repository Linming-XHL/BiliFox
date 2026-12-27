import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile
from configure_android import ABIS, candidates, verify_apks

def digest(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()

class NativeSelectionTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.apks = self.root / "apks"
        self.apks.mkdir()
        for abi in ABIS:
            directory = self.root / f"slim-mpv-{abi}"
            directory.mkdir()
            native = f"verified library for {abi}".encode()
            (directory / "libmpv.so").write_bytes(native)
            jar = directory / f"default-{abi}.jar"
            with ZipFile(jar, "w") as z:
                z.writestr(f"lib/{abi}/libmpv.so", native)
            (directory / "size-report.json").write_text(json.dumps({
                "abi": abi, "required_exports": 59, "before_deflate_bytes": 300,
                "after_deflate_bytes": 200, "after_bytes": len(native),
                "after_jar_bytes": jar.stat().st_size,
                "candidate_jar_sha256": digest(jar.read_bytes())
            }))
            with ZipFile(self.apks / f"app-{abi}-release.apk", "w") as z:
                z.writestr(f"lib/{abi}/libmpv.so", native)

    def tearDown(self):
        self.temp.cleanup()

    def test_all_abis_match_apks(self):
        selected = candidates(self.root)
        self.assertEqual(set(ABIS), set(selected))
        verify_apks(self.root, selected, self.apks)

    def test_missing_abi_is_rejected(self):
        (self.root / "slim-mpv-arm64-v8a" / "size-report.json").unlink()
        with self.assertRaises(FileNotFoundError):
            candidates(self.root)

    def test_modified_candidate_is_rejected(self):
        (self.root / "slim-mpv-arm64-v8a" / "libmpv.so").write_bytes(b"wrong")
        with self.assertRaises(SystemExit):
            candidates(self.root)

    def test_wrong_apk_engine_is_rejected(self):
        selected = candidates(self.root)
        with ZipFile(self.apks / "app-arm64-v8a-release.apk", "w") as z:
            z.writestr("lib/arm64-v8a/libmpv.so", b"baseline")
        with self.assertRaises(SystemExit):
            verify_apks(self.root, selected, self.apks)

if __name__ == "__main__":
    unittest.main()
