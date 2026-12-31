#!/usr/bin/env python3
"""Verify and select the lean Windows libmpv built by this workflow run."""
from pathlib import Path
from urllib.parse import urljoin, urlparse
from urllib.request import url2pathname, urlopen
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import zlib

REVISION = '73771ec38176be2d984a3049c28177bce23b54a0'
PLUGIN = 'media_kit_libs_windows_video'
CMAKE = 'libs/windows/media_kit_libs_windows_video/windows/CMakeLists.txt'
BASELINE_URL = ('https://github.com/bggRGjQaUbCoE/mpv-winbuild-cmake/releases/'
                'download/20260607/mpv-dev-x86_64-20260607-git-43b14a4.7z')
BASELINE_SHA256 = '4efaccac571b390ba12db822a0acb50a89e9ccf0797827ca0d3b223341ceff52'
DLL = 'libmpv-2.dll'
MARKER = '# BiliFox verified Windows native profile'


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def pe_exports(path: Path) -> set[str]:
    """Parse the PE32+ export name table without trusting filename/architecture."""
    data = path.read_bytes()
    u16 = lambda pos: struct.unpack_from('<H', data, pos)[0]
    u32 = lambda pos: struct.unpack_from('<I', data, pos)[0]
    if len(data) < 64 or data[:2] != b'MZ':
        raise ValueError('Not a PE DLL')
    pe = u32(0x3c)
    if data[pe:pe + 4] != b'PE\0\0' or u16(pe + 4) != 0x8664:
        raise ValueError('Not an AMD64 PE DLL')
    sections = u16(pe + 6)
    opt = pe + 24
    if u16(opt) != 0x20b or not (u16(pe + 22) & 0x2000):
        raise ValueError('Not a PE32+ DLL')
    first = opt + u16(pe + 20)

    def rva_offset(rva: int) -> int:
        for i in range(sections):
            at = first + 40 * i
            virtual, address, size, raw = (u32(at + b) for b in (8, 12, 16, 20))
            if address <= rva < address + max(virtual, size):
                return raw + rva - address
        raise ValueError(f'Unmapped PE RVA {rva:#x}')

    directory = rva_offset(u32(opt + 112))
    names = u32(directory + 24)
    table = rva_offset(u32(directory + 32))
    result = set()
    for i in range(names):
        pos = rva_offset(u32(table + 4 * i))
        end = data.index(b'\0', pos)
        result.add(data[pos:end].decode('ascii'))
    return result


def verify_manifest(candidate: Path) -> None:
    names = set()
    for line in (candidate / 'SHA256SUMS').read_text().splitlines():
        expected, relative = line.split('  ', 1)
        path = (candidate / relative).resolve()
        if not path.is_relative_to(candidate.resolve()):
            raise ValueError('Invalid manifest path')
        if digest(path) != expected:
            raise ValueError(f'Native artifact SHA-256 mismatch: {relative}')
        names.add(relative)
    required = {DLL, 'libmpv.dll.a', 'include/mpv/client.h',
                'include/mpv/render.h', 'include/mpv/render_gl.h',
                'include/mpv/stream_cb.h', 'smoke.exe', 'mpv-LICENSE.LGPL',
                'ffmpeg-COPYING.LGPLv3', 'build-sources.txt'}
    if not required.issubset(names):
        raise ValueError('Native artifact manifest is incomplete')


def get_baseline(folder: Path) -> Path:
    folder.mkdir(parents=True, exist_ok=True)
    archive = folder / 'baseline.7z'
    if not archive.exists():
        with urlopen(BASELINE_URL, timeout=120) as response, archive.open('wb') as out:
            shutil.copyfileobj(response, out)
    if digest(archive) != BASELINE_SHA256:
        raise ValueError('Unexpected baseline archive SHA-256')
    seven = shutil.which('7z') or str(Path(os.environ['ProgramFiles']) / '7-Zip/7z.exe')
    extracted = folder / 'baseline'
    extracted.mkdir(exist_ok=True)
    subprocess.run([seven, 'x', '-y', f'-o{extracted}', str(archive)], check=True)
    return extracted


def compare(baseline: Path, candidate: Path) -> None:
    old = pe_exports(baseline / DLL)
    new = pe_exports(candidate / DLL)
    # Preserve every old public mpv_* API export, not an arbitrary symbol count.
    required = {name for name in old if name.startswith('mpv_')}
    if len(required) < 50 or required - new:
        raise ValueError(f'Missing previous MPV API: {sorted(required - new)}')
    print(f'Preserved all {len(required)} previous public mpv exports')
    old_data = (baseline / DLL).read_bytes()
    new_data = (candidate / DLL).read_bytes()
    old_size = len(zlib.compress(old_data, 9))
    new_size = len(zlib.compress(new_data, 9))
    print(f'libmpv bytes {len(old_data):,} -> {len(new_data):,}; '
          f'Deflate {old_size:,} -> {new_size:,}')
    # New functionality can add some bytes, but never accidentally switch to
    # the >159MB official full DLL or remove the previous lean profile.
    if len(new_data) > len(old_data) * 1.4 or new_size > old_size * 1.4:
        raise ValueError('New Windows libmpv exceeds lean package budget (+40%)')


def patch_plugin(project: Path, candidate: Path) -> None:
    config = project / '.dart_tool/package_config.json'
    packages = json.loads(config.read_text(encoding='utf-8'))['packages']
    package = next(p for p in packages if p['name'] == PLUGIN)
    uri = urlparse(urljoin(config.resolve().as_uri(), package['rootUri']))
    if uri.scheme != 'file':
        raise ValueError('Expected local Flutter Git checkout')
    root = Path(url2pathname(uri.path))
    repo = Path(subprocess.check_output(['git', '-C', str(root), 'rev-parse',
                                         '--show-toplevel'], text=True).strip())
    revision = subprocess.check_output(['git', '-C', str(repo), 'rev-parse',
                                        'HEAD'], text=True).strip()
    if revision != REVISION or (repo / CMAKE).resolve() != (root / 'windows/CMakeLists.txt').resolve():
        raise ValueError(f'Unexpected {PLUGIN} revision/location: {revision}')
    cmake = repo / CMAKE
    original = subprocess.check_output(['git', '-C', str(repo), 'show', f'HEAD:{CMAKE}'], encoding='utf-8')
    current = cmake.read_text(encoding='utf-8')
    if current != original and MARKER not in current:
        raise ValueError('Refusing to overwrite unrelated plugin modification')
    start = original.index('# libmpv archive containing the pre-built shared libraries & headers.')
    end = original.index('# ------------------------------------------------------------------------------', start)
    path = candidate.resolve().as_posix()
    if any(c in path for c in '";\\$'):
        raise ValueError('Unexpected native artifact path')
    replacement = f'''{MARKER}
set(BILIFOX_NATIVE "{path}")
set(LIBMPV_SRC "${{CMAKE_BINARY_DIR}}/libmpv")
file(MAKE_DIRECTORY "${{LIBMPV_SRC}}/include")
foreach(asset libmpv-2.dll libmpv.dll.a mpv-LICENSE.LGPL ffmpeg-COPYING.LGPLv3)
  configure_file("${{BILIFOX_NATIVE}}/${{asset}}" "${{LIBMPV_SRC}}/${{asset}}" COPYONLY)
endforeach()
configure_file("${{BILIFOX_NATIVE}}/build-sources.txt" "${{LIBMPV_SRC}}/mpv-build-sources.txt" COPYONLY)
file(COPY "${{BILIFOX_NATIVE}}/include/mpv/" DESTINATION "${{LIBMPV_SRC}}/include")

'''
    patched = original[:start] + replacement + original[end:]
    bundled = '  "${LIBMPV_SRC}/libmpv-2.dll"\n'
    if patched.count(bundled) != 1:
        raise ValueError('Unexpected media-kit bundled file list')
    notices = ''.join(f'  "${{LIBMPV_SRC}}/{name}"\n' for name in (
        'mpv-LICENSE.LGPL', 'ffmpeg-COPYING.LGPLv3', 'mpv-build-sources.txt'))
    cmake.write_text(patched.replace(bundled, bundled + notices), encoding='utf-8')
    print('Configured verified libmpv in pinned media-kit; ANGLE block unchanged')


if __name__ == '__main__':
    mode, folder, other = sys.argv[1:4]
    candidate = Path(folder)
    verify_manifest(candidate)
    if mode == 'configure':
        baseline = get_baseline(Path(other))
        compare(baseline, candidate)
        patch_plugin(Path.cwd(), candidate)
    elif mode == 'verify-package':
        if digest(Path(other) / DLL) != digest(candidate / DLL):
            raise ValueError('Packaged libmpv does not match verified candidate')
        for source, packaged in (('mpv-LICENSE.LGPL', 'mpv-LICENSE.LGPL'),
                                 ('ffmpeg-COPYING.LGPLv3', 'ffmpeg-COPYING.LGPLv3'),
                                 ('build-sources.txt', 'mpv-build-sources.txt')):
            if digest(Path(other) / packaged) != digest(candidate / source):
                raise ValueError(f'Packaged native source/license notice mismatch: {packaged}')
        print('Packaged libmpv and source/license notices SHA-256 verified:', digest(candidate / DLL))
    else:
        raise SystemExit('Expected configure or verify-package')
