#!/usr/bin/env bash
# Run only inside the pinned BtbN win64-lgpl cross-builder. Reuse its
# cross-compiler and static dependency set rather than building a toolchain.
set -euo pipefail
export LC_ALL=C

: "${FFBUILD_PREFIX:?Expected the pinned Windows LGPL cross-builder}"
: "${FFBUILD_TOOLCHAIN:?Missing cross target}"
[[ "$FFBUILD_TOOLCHAIN" == x86_64-w64-mingw32 && "$VARIANT" == lgpl ]]
SOURCE_TOOLS=${1:-/src/tools/mpv}
WORK=${2:-/work}
: "${BILIFOX_MPV_IMAGE:?Expected the pinned cross-builder image reference}"
MPV_REV=b0841e8c4d156b8403dc1876c4cbd9011eb583f3 # v0.42.0
FFMPEG_REV=76c070aa057b590b75343e848f8b98b03c496572 # n9.0.3
VENDOR_REV=d143f2afa6f90ec7444ba16cb2987eca3db2c7ee # 20260607
ANGLE_REV=6ea96bcca6d7f05199f5565c6d5c4722af7269da
ARCHIVE_REV=4dde0f509c25dacb8e3edcac84d80eedb3013ca9
UCHARDET_REV=ae6302a016088ad07177f86d417b20010053632b # v0.0.8

mkdir -p "$WORK/source" "$WORK/output"
cd "$WORK/source"
fetch() {
    local repository=$1 revision=$2 directory=$3
    git init -q "$directory"
    git -C "$directory" fetch --depth=1 "$repository" "$revision"
    git -C "$directory" checkout --detach FETCH_HEAD
    [[ $(git -C "$directory" rev-parse HEAD) == "$revision" ]]
}
fetch https://github.com/mpv-player/mpv.git "$MPV_REV" mpv
git -C mpv fetch --depth=1 https://github.com/mpv-player/mpv.git refs/tags/v0.42.0:refs/tags/v0.42.0
[[ $(git -C mpv rev-parse v0.42.0^{commit}) == "$MPV_REV" ]]
fetch https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_REV" ffmpeg
fetch https://github.com/bggRGjQaUbCoE/mpv-winbuild-cmake.git "$VENDOR_REV" vendor
fetch https://github.com/libarchive/libarchive.git "$ARCHIVE_REV" libarchive

# Only ANGLE headers are needed here; runtime ANGLE stays exactly the existing
# media-kit package. Do not build an additional ANGLE or replace its DLLs.
git init -q angle
git -C angle sparse-checkout init --cone
git -C angle sparse-checkout set include/EGL include/KHR
git -C angle remote add origin https://github.com/google/angle.git
git -C angle config remote.origin.promisor true
git -C angle config remote.origin.partialclonefilter blob:none
git -C angle fetch --depth=1 --filter=blob:none origin "$ANGLE_REV"
git -C angle checkout --detach FETCH_HEAD
[[ $(git -C angle rev-parse HEAD) == "$ANGLE_REV" ]]
cp -a angle/include/EGL angle/include/KHR "$FFBUILD_PREFIX/include/"

# The exact vendor allowlists are read from its pinned source rather than
# copying or manually keeping a second long list of supported codecs.
flags_text=$(python3 "$SOURCE_TOOLS/windows_profile.py" vendor/packages/ffmpeg.cmake)
mapfile -t profile <<< "$flags_text"
export CFLAGS="$CFLAGS -march=x86-64 -mtune=generic"
export CXXFLAGS="$CXXFLAGS -march=x86-64 -mtune=generic"
printf '%s\n' "${profile[@]}" > "$WORK/output/ffmpeg-profile.txt"
# The cross image supplies static dependencies, as in upstream mpv's own MinGW
# full-build job. Keep TLS verification on. Windows uses the OS certificate
# store through SChannel; the existing native BiliFox renderer is not changed.
pushd ffmpeg
./configure --prefix="$FFBUILD_PREFIX" --pkg-config-flags="--static" \
    $FFBUILD_TARGET_FLAGS \
    --cc="$CC" --cxx="$CXX" --ar="$AR" --ranlib="$RANLIB" --nm="$NM" \
    --extra-cflags="$FF_CFLAGS -march=x86-64 -mtune=generic" \
    --extra-cxxflags="$FF_CXXFLAGS -march=x86-64 -mtune=generic" \
    --extra-libs="$FF_LIBS" --extra-ldflags="$FF_LDFLAGS" \
    --extra-ldexeflags="$FF_LDEXEFLAGS" \
    --enable-cross-compile --disable-debug --enable-version3 \
    "${profile[@]}" || { cat ffbuild/config.log; exit 1; }
make -j"$(nproc)"
make install
cp config_components.h "$WORK/output/ffmpeg-config-components.h"
popd

# Components used by the previous vendor profile but not in the cross image.
# Follow official mpv CI's static libarchive / uchardet build recipe.
cmake -S libarchive -B libarchive/build -GNinja \
    -DCMAKE_TOOLCHAIN_FILE="$FFBUILD_CMAKE_TOOLCHAIN" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$FFBUILD_PREFIX" \
    -DBUILD_SHARED_LIBS=OFF -DENABLE_CAT=OFF -DENABLE_CPIO=OFF \
    -DENABLE_TAR=OFF -DENABLE_TEST=OFF -DENABLE_UNZIP=OFF \
    -DENABLE_LIBXML2=OFF -DENABLE_OPENSSL=OFF -DENABLE_PCRE2POSIX=OFF
ninja -C libarchive/build install

fetch https://gitlab.freedesktop.org/uchardet/uchardet.git "$UCHARDET_REV" uchardet
cmake -S uchardet -B uchardet/build -GNinja \
    -DCMAKE_TOOLCHAIN_FILE="$FFBUILD_CMAKE_TOOLCHAIN" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$FFBUILD_PREFIX" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DBUILD_SHARED_LIBS=OFF -DBUILD_BINARY=OFF
ninja -C uchardet/build install

pushd mpv
pkg-config --atleast-version=7.387.0 libplacebo
# Same LGPL, LTO, GL/ANGLE, VLC-independent static dependencies and hardware
# routes as the vendor. The new D3D11 and libcurl paths are additive.
meson setup build --cross-file /cross.meson --buildtype=release \
    --prefer-static --default-library=shared \
    -Dlibmpv=true -Dcplayer=false -Dgpl=false -Db_lto=true \
    -Dc_link_args="$FF_LIBS -L$FFBUILD_PREFIX/lib -liconv" \
    -Dcpp_link_args="$FF_LIBS -L$FFBUILD_PREFIX/lib -liconv" \
    -Dgl=enabled -Degl-angle=enabled -Degl-angle-lib=disabled \
    -Dd3d11=enabled -Dlcms2=enabled -Duchardet=enabled \
    -Dshaderc=enabled -Dspirv-cross=enabled -Dvulkan=enabled \
    -Dlibarchive=enabled -Dlibcurl=enabled \
    -Dlua=disabled -Djavascript=disabled -Dopenal=disabled \
    -Dvapoursynth=disabled -Dsubrandr=disabled -Dpdf-build=disabled \
    -Dtests=false
meson compile -C build
mkdir -p "$WORK/output/include/mpv"
cp build/libmpv-2.dll build/libmpv.dll.a "$WORK/output/"
cp include/mpv/*.h "$WORK/output/include/mpv/"
"$CC" -O2 -march=x86-64 -mtune=generic -Iinclude \
    "$SOURCE_TOOLS/smoke_windows.c" build/libmpv.dll.a \
    -static-libgcc -o "$WORK/output/smoke.exe"
cp LICENSE.LGPL "$WORK/output/mpv-LICENSE.LGPL"
cp ../ffmpeg/COPYING.LGPLv3 "$WORK/output/ffmpeg-COPYING.LGPLv3"
"${FFBUILD_CROSS_PREFIX}strip" "$WORK/output/libmpv-2.dll"
meson introspect build --buildoptions > "$WORK/output/mpv-buildoptions.json"
# The architecture and exported symbols are checked again on the Windows runner.
"${FFBUILD_CROSS_PREFIX}objdump" -p "$WORK/output/libmpv-2.dll" > "$WORK/output/pe-imports-exports.txt"
PLACEBO_VERSION=$(pkg-config --modversion libplacebo)
printf 'mpv=%s\nffmpeg=%s\nlibplacebo=%s\nvendor-profile=%s\nangle=%s\nlibarchive=%s\nuchardet=%s\ncontainer=%s\n' \
    "$MPV_REV" "$FFMPEG_REV" "$PLACEBO_VERSION" "$VENDOR_REV" "$ANGLE_REV" "$ARCHIVE_REV" "$(git -C ../uchardet rev-parse HEAD)" "$BILIFOX_MPV_IMAGE" > "$WORK/output/build-sources.txt"
(cd "$WORK/output" && sha256sum libmpv-2.dll libmpv.dll.a smoke.exe mpv-LICENSE.LGPL ffmpeg-COPYING.LGPLv3 build-sources.txt include/mpv/*.h > SHA256SUMS)
ls -lh "$WORK/output/libmpv-2.dll"
popd
