#!/usr/bin/env python3
"""Reuse the previously shipped vendor's allowlists for a lean Windows FFmpeg."""
from pathlib import Path
import sys

# The existing vendor build disables all codecs, demuxers, parsers, protocols,
# muxers and filters, then explicitly enables the below-selected functionality.
# Keep those allowlists unchanged. New mpv's source does not need the command
# line player's documentation, Lua/JS, optical-disc menus, or separate player.
# The official BtbN LGPL cross image contains SChannel rather than OpenSSL.
# libbs2b/libmysofa/libspeex were enabled in the old profile but their respective
# filters and codecs were not part of its allowlist. FFmpeg 9 removed libshaderc
# (mpv's own shaderc is still required).
OMIT = {
    '--enable-openssl', '--enable-libbs2b', '--enable-libmysofa',
    '--enable-libspeex', '--enable-libshaderc',
}


def profile(source: str) -> list[str]:
    flags = [line.strip() for line in source.splitlines()
             if line.strip().startswith(('--enable-', '--disable-'))]
    if not {'--disable-decoders', '--disable-demuxers', '--enable-small',
            '--enable-runtime-cpudetect', '--enable-decoder=h264*',
            '--enable-decoder=hevc*', '--enable-decoder=vp9*',
            '--enable-decoder=av1*', '--enable-decoder=aac*',
            '--enable-hwaccels', '--enable-d3d11va', '--enable-dxva2',
            '--enable-libwebp'}.issubset(flags):
        raise ValueError('Unexpected vendor profile; inspect the pinned source')
    # The vendor pin had --enable-libmfx followed by --disable-libmfx,
    # preserving the effective setting avoids changing QuickSync behavior.
    return [flag for flag in flags if flag not in OMIT] + [
        '--enable-schannel', '--enable-pthreads', '--disable-w32threads',
        '--enable-ffnvcodec', '--enable-cuda-llvm', '--enable-cuvid',
        '--enable-nvdec', '--enable-nvenc', '--enable-lto',
        # Keep the app's screenshot and volume/normalization capabilities.
        '--enable-encoder=libwebp,libwebp_anim', '--enable-muxer=image2,spdif,webp',
        '--enable-filter=loudnorm,volume,atempo,aresample,scale,format',
    ]


if __name__ == '__main__':
    print('\n'.join(profile(Path(sys.argv[1]).read_text())))
