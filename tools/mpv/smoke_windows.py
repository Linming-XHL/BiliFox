#!/usr/bin/env python3
"""Software decode and media-kit command A/B on the native Windows runner."""
from pathlib import Path
import os
import shutil
import subprocess
import sys


def ffmpeg(*args: str) -> None:
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', *args], check=True)


def fixtures(folder: Path) -> list[tuple[str, str, str]]:
    folder.mkdir(parents=True, exist_ok=True)
    items = []
    video_source = ['-f', 'lavfi', '-i', 'testsrc2=size=160x90:rate=60:duration=1.25']
    for encoder, options in (
        ('libx264', ['-preset', 'ultrafast']),
        ('libx265', ['-preset', 'ultrafast', '-x265-params', 'pools=none:frame-threads=1']),
        ('libaom-av1', ['-cpu-used', '8']),
        ('libvpx-vp9', ['-deadline', 'realtime', '-cpu-used', '8']),
    ):
        path = folder / f'{encoder}.mkv'
        ffmpeg(*video_source, '-c:v', encoder, *options, '-threads', '2',
               '-pix_fmt', 'yuv420p', '-an', str(path))
        items.append((str(path), '1', '0'))
    for encoder, name in (('aac', 'audio.m4a'), ('flac', 'audio.flac'),
                          ('libopus', 'audio-opus.mka')):
        path = folder / name
        ffmpeg('-f', 'lavfi', '-i', 'sine=frequency=1000:duration=1.25',
               '-c:a', encoder, str(path))
        items.append((str(path), '0', '1'))
    video = folder / 'video.mp4'
    ffmpeg(*video_source, '-c:v', 'libx264', '-preset', 'ultrafast',
           '-pix_fmt', 'yuv420p', '-an', str(video))
    audio = folder / 'audio.m4a'
    # EDL length-prefix syntax is precisely the player's split URL mechanism.
    video_url, audio_url = video.as_uri(), audio.as_uri()
    edl = (f'edl://!no_chapters;%{len(video_url.encode())}%{video_url};'
           f'!new_stream;!no_chapters;%{len(audio_url.encode())}%{audio_url}')
    items.append((edl, '1', '1'))
    return items


if __name__ == '__main__':
    native, baseline, runtime, work = map(lambda s: Path(s).resolve(), sys.argv[1:5])
    items = fixtures(work / 'fixtures')
    # Keep each DLL in a separate process and executable directory. The
    # packaged application directory supplies the unchanged ANGLE/Vulkan DLLs.
    env = os.environ.copy()
    env['PATH'] = str(runtime) + os.pathsep + env.get('PATH', '')
    for name, folder, version in (('baseline', baseline, '-'),
                                  ('candidate', native, '0.42.0')):
        target = work / name
        target.mkdir(parents=True, exist_ok=True)
        shutil.copy2(native / 'smoke.exe', target)
        shutil.copy2(folder / 'libmpv-2.dll', target)
        for media, video, audio in items:
            print(name, media, flush=True)
            subprocess.run([str(target / 'smoke.exe'), media, video, audio, version],
                           cwd=target, env=env, check=True, timeout=60)
        print(f'{name}: {len(items)} native playback checks passed', flush=True)
