#!/usr/bin/env bash
# Builds libmpv-2.dll for Windows x64 (cross-compiled on Linux with mingw-w64).
#
# Only what the WhiteCanvas "mpv Player" extension needs is built in, and nothing under the GPL,
# so the result is LGPL 2.1 or later (mpv is configured with -Dgpl=false):
#   mpv (LGPL 2.1+ with -Dgpl=false)   the player library; Direct3D 11 output only, no scripting
#   FFmpeg (LGPL 2.1+)                 demuxers and the built-in decoders, d3d11va / dxva2
#   dav1d (BSD-2-Clause)               AV1 decoding
#   nv-codec-headers (MIT)             NVIDIA decoding (headers only; the driver is loaded at run time)
#   zlib (zlib)                        deflate data
#   libass (ISC)                       subtitles, with FreeType (FTL), FriBidi (LGPL 2.1+), HarfBuzz (MIT)
#   libplacebo (LGPL 2.1+)             required by mpv
#   Vulkan-Headers (Apache-2.0 OR MIT) headers that libplacebo includes (Vulkan itself is not built in)
#   shaderc (Apache-2.0), glslang (BSD-3-Clause and others), SPIRV-Tools (Apache-2.0),
#   SPIRV-Headers (MIT), SPIRV-Cross (Apache-2.0)   shader translation for Direct3D 11
#
# Usage: ./build.sh
#   needs: mingw-w64 (the posix-thread compilers), nasm, meson, ninja, cmake, pkg-config, python3, curl, xz
# Output:
#   out/dist/libmpv-2.dll, out/dist/include/mpv/, out/dist/licenses/, out/dist/BUILDINFO.txt
#   out/sources/   the exact source archives used (published next to the binary)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=versions.env
source "$ROOT/versions.env"

HOST=x86_64-w64-mingw32
# The posix-thread compilers: the C++ parts (shaderc, SPIRV-Cross, HarfBuzz) use std::thread / std::mutex.
CC="$HOST-gcc-posix"
CXX="$HOST-g++-posix"
OUT="$ROOT/out"
SRC="$OUT/sources"
WORK="$OUT/work"
PREFIX="$OUT/prefix"
DIST="$OUT/dist"
JOBS="$(nproc)"

# KEEP_PREFIX=1 keeps what earlier runs installed into out/prefix and skips rebuilding those libraries
# (for working on the later steps). A release build always starts clean.
if [[ "${KEEP_PREFIX:-0}" == 1 ]]; then
  rm -rf "$WORK" "$DIST"
else
  rm -rf "$WORK" "$PREFIX" "$DIST"
fi
mkdir -p "$SRC" "$WORK" "$PREFIX/lib/pkgconfig" "$PREFIX/include" "$DIST/licenses" "$DIST/include"

export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"

built() { [[ -f "$PREFIX/.built-$1" ]]; }
mark() { touch "$PREFIX/.built-$1"; }

# Downloads an archive (once), checks its sha256 when pinned, and unpacks it into $WORK/<name>.
# Archives that GitHub names only by a tag or a commit are saved as <name>-<that name>.
fetch() {
  local name="$1" url="$2" sha="$3"
  local base
  base="$(basename "$url")"
  local file="$SRC/$base"
  [[ "$base" == "$name"* ]] || file="$SRC/$name-$base"
  if [[ ! -f "$file" ]]; then
    curl -fL --retry 3 -o "$file" "$url"
  fi
  local got
  got="$(sha256sum "$file" | cut -d' ' -f1)"
  echo "sha256 $got  $(basename "$file")"
  if [[ -n "$sha" && "$got" != "$sha" ]]; then
    echo "error: sha256 of $(basename "$file") does not match versions.env" >&2
    exit 1
  fi
  mkdir -p "$WORK/$name"
  tar -xf "$file" -C "$WORK/$name" --strip-components=1
}

fetch zlib "$ZLIB_URL" "$ZLIB_SHA256"
fetch dav1d "$DAV1D_URL" "$DAV1D_SHA256"
fetch nv-codec-headers "$NVCODEC_URL" "$NVCODEC_SHA256"
fetch ffmpeg "$FFMPEG_URL" "$FFMPEG_SHA256"
fetch freetype "$FREETYPE_URL" "$FREETYPE_SHA256"
fetch fribidi "$FRIBIDI_URL" "$FRIBIDI_SHA256"
fetch harfbuzz "$HARFBUZZ_URL" "$HARFBUZZ_SHA256"
fetch libass "$LIBASS_URL" "$LIBASS_SHA256"
fetch spirv-cross "$SPIRV_CROSS_URL" "$SPIRV_CROSS_SHA256"
fetch shaderc "$SHADERC_URL" "$SHADERC_SHA256"
fetch glslang "$GLSLANG_URL" "$GLSLANG_SHA256"
fetch spirv-tools "$SPIRV_TOOLS_URL" "$SPIRV_TOOLS_SHA256"
fetch spirv-headers "$SPIRV_HEADERS_URL" "$SPIRV_HEADERS_SHA256"
fetch libplacebo "$LIBPLACEBO_URL" "$LIBPLACEBO_SHA256"
fetch jinja "$JINJA_URL" "$JINJA_SHA256"
fetch markupsafe "$MARKUPSAFE_URL" "$MARKUPSAFE_SHA256"
fetch vulkan-headers "$VULKAN_HEADERS_URL" "$VULKAN_HEADERS_SHA256"
fetch mpv "$MPV_URL" "$MPV_SHA256"

cat > "$WORK/cross.meson" <<EOF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$HOST-ar'
strip = '$HOST-strip'
windres = '$HOST-windres'
dlltool = '$HOST-dlltool'
pkg-config = 'pkg-config'

[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOF

cat > "$WORK/toolchain.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_C_COMPILER $CC)
set(CMAKE_CXX_COMPILER $CXX)
set(CMAKE_RC_COMPILER $HOST-windres)
set(CMAKE_FIND_ROOT_PATH $PREFIX)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
EOF

MESON_COMMON=(--cross-file "$WORK/cross.meson" --prefix="$PREFIX" --libdir=lib --buildtype=release --default-library=static)

# --- zlib -------------------------------------------------------------
if ! built zlib; then
(
  cd "$WORK/zlib"
  make -f win32/Makefile.gcc PREFIX="$HOST-" CC="$CC" -j"$JOBS" libz.a
  install -m644 libz.a "$PREFIX/lib/"
  install -m644 zlib.h zconf.h "$PREFIX/include/"
  cat > "$PREFIX/lib/pkgconfig/zlib.pc" <<EOF
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: zlib
Description: zlib compression library
Version: $ZLIB_VERSION
Libs: -L\${libdir} -lz
Cflags: -I\${includedir}
EOF
)
mark zlib
fi

# --- dav1d ------------------------------------------------------------
if ! built dav1d; then
(
  cd "$WORK/dav1d"
  meson setup build "${MESON_COMMON[@]}" -Denable_tools=false -Denable_tests=false -Denable_examples=false
  ninja -C build -j"$JOBS" install
)
mark dav1d
fi

# --- nv-codec-headers -------------------------------------------------
make -C "$WORK/nv-codec-headers" PREFIX="$PREFIX" install

# --- FFmpeg (libraries only) ------------------------------------------
# --disable-autodetect: build in only what is listed here (nothing found by chance on the build machine).
# Without --enable-gpl / --enable-version3 the result stays LGPL 2.1+; configure refuses GPL parts.
FFMPEG_FLAGS=(
  --prefix="$PREFIX"
  --target-os=mingw32 --arch=x86_64 --cross-prefix="$HOST-" --cc="$CC" --cxx="$CXX"
  --pkg-config=pkg-config --pkg-config-flags=--static
  --enable-static --disable-shared
  --disable-debug --disable-doc --disable-programs
  --disable-autodetect
  --enable-w32threads
  --enable-zlib
  --enable-libdav1d
  --enable-d3d11va --enable-dxva2
  --enable-ffnvcodec --enable-cuda --enable-cuvid --enable-nvdec
  --extra-cflags="-I$PREFIX/include"
  --extra-ldflags="-L$PREFIX/lib"
)
if ! built ffmpeg; then
(
  cd "$WORK/ffmpeg"
  ./configure "${FFMPEG_FLAGS[@]}"
  make -j"$JOBS"
  make install
)
mark ffmpeg
fi

# --- FreeType ---------------------------------------------------------
if ! built freetype; then
(
  cd "$WORK/freetype"
  meson setup build "${MESON_COMMON[@]}" \
    -Dharfbuzz=disabled -Dpng=disabled -Dbzip2=disabled -Dbrotli=disabled -Dzlib=system -Dtests=disabled
  ninja -C build -j"$JOBS" install
)
mark freetype
fi

# --- FriBidi ----------------------------------------------------------
if ! built fribidi; then
(
  cd "$WORK/fribidi"
  meson setup build "${MESON_COMMON[@]}" -Ddocs=false -Dbin=false -Dtests=false
  ninja -C build -j"$JOBS" install
)
mark fribidi
fi

# --- HarfBuzz ---------------------------------------------------------
if ! built harfbuzz; then
(
  cd "$WORK/harfbuzz"
  meson setup build "${MESON_COMMON[@]}" \
    -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled -Dicu=disabled \
    -Dgdi=disabled -Ddirectwrite=disabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled \
    -Dintrospection=disabled -Dbenchmark=disabled
  ninja -C build -j"$JOBS" install
)
mark harfbuzz
fi

# --- libass -----------------------------------------------------------
# Fonts come from DirectWrite (the fonts installed in Windows); no fontconfig.
if ! built libass; then
(
  cd "$WORK/libass"
  ./configure --host="$HOST" --prefix="$PREFIX" CC="$CC" CXX="$CXX" \
    --enable-static --disable-shared --disable-fontconfig --disable-libunibreak --disable-require-system-font-provider
  make -j"$JOBS"
  make install
)
mark libass
fi

# --- SPIRV-Cross ------------------------------------------------------
if ! built spirv-cross; then
(
  cd "$WORK/spirv-cross"
  cmake -S . -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE="$WORK/toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DSPIRV_CROSS_STATIC=ON -DSPIRV_CROSS_SHARED=OFF -DSPIRV_CROSS_CLI=OFF \
    -DSPIRV_CROSS_ENABLE_TESTS=OFF -DSPIRV_CROSS_ENABLE_C_API=ON
  cmake --build build -j"$JOBS"
  cmake --install build
)
mark spirv-cross
fi
# mpv and libplacebo look for the C API under the name of the shared library (spirv-cross-c-shared).
# Point that name at the static libraries. The version is the C API version from SPIRV-Cross's CMakeLists.txt
# (libplacebo checks it). Written on every run, also when the libraries above were reused.
SPIRV_CROSS_ABI="$(sed -n 's/^set(spirv-cross-abi-\(major\|minor\|patch\) \([0-9]*\)).*/\2/p' "$WORK/spirv-cross/CMakeLists.txt" | paste -sd.)"
if [[ ! "$SPIRV_CROSS_ABI" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: could not read the C API version of SPIRV-Cross (got '$SPIRV_CROSS_ABI')" >&2
  exit 1
fi
cat > "$PREFIX/lib/pkgconfig/spirv-cross-c-shared.pc" <<EOF
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include/spirv_cross
Name: spirv-cross-c-shared
Description: C API for SPIRV-Cross (static)
Version: $SPIRV_CROSS_ABI
Libs: -L\${libdir} -lspirv-cross-c -lspirv-cross-hlsl -lspirv-cross-msl -lspirv-cross-reflect -lspirv-cross-cpp -lspirv-cross-glsl -lspirv-cross-util -lspirv-cross-core -lstdc++
Cflags: -I\${includedir}
EOF

# --- shaderc (with glslang, SPIRV-Tools, SPIRV-Headers) ----------------
if ! built shaderc; then
(
  cd "$WORK/shaderc"
  ln -sfn "$WORK/glslang" third_party/glslang
  ln -sfn "$WORK/spirv-tools" third_party/spirv-tools
  ln -sfn "$WORK/spirv-headers" third_party/spirv-headers
  cmake -S . -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE="$WORK/toolchain.cmake" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF \
    -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON -DSHADERC_SKIP_COPYRIGHT_CHECK=ON \
    -DSHADERC_SKIP_EXECUTABLES=ON \
    -DSPIRV_SKIP_EXECUTABLES=ON -DSPIRV_SKIP_TESTS=ON -DSPIRV_HEADERS_SKIP_EXAMPLES=ON \
    -DENABLE_GLSLANG_BINARIES=OFF -DSPIRV_TOOLS_BUILD_STATIC=ON -DSPIRV_TOOLS_LIBRARY_TYPE=STATIC \
    -DSPIRV_WERROR=OFF
  cmake --build build -j"$JOBS"
  # Only the combined static library and the headers are needed.
  install -m644 build/libshaderc/libshaderc_combined.a "$PREFIX/lib/"
  cp -r libshaderc/include/shaderc "$PREFIX/include/"
  cat > "$PREFIX/lib/pkgconfig/shaderc.pc" <<EOF
prefix=$PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: shaderc
Description: Tools and libraries for Vulkan shader compilation (combined static library)
Version: $SHADERC_VERSION
Libs: -L\${libdir} -lshaderc_combined -lstdc++
Cflags: -I\${includedir}
EOF
)
mark shaderc
fi

# --- libplacebo -------------------------------------------------------
# Direct3D 11 only. Its build scripts import jinja2 and markupsafe from 3rdparty/, and its sources include the
# Vulkan headers even when Vulkan is off (git submodules upstream).
(
  cd "$WORK/libplacebo"
  rm -rf 3rdparty/jinja 3rdparty/markupsafe 3rdparty/Vulkan-Headers
  ln -sfn "$WORK/jinja" 3rdparty/jinja
  ln -sfn "$WORK/markupsafe" 3rdparty/markupsafe
  ln -sfn "$WORK/vulkan-headers" 3rdparty/Vulkan-Headers
  meson setup build "${MESON_COMMON[@]}" \
    -Dd3d11=enabled -Dshaderc=enabled -Dglslang=disabled -Dvulkan=disabled -Dopengl=disabled \
    -Dlcms=disabled -Ddovi=disabled -Dlibdovi=disabled -Dxxhash=disabled -Dunwind=disabled \
    -Ddemos=false -Dtests=false
  ninja -C build -j"$JOBS" install
)

# --- mpv --------------------------------------------------------------
# -Dgpl=false: LGPL build. Everything not needed for playing a file inside another program's window is off.
MPV_FLAGS=(
  -Dgpl=false -Dlibmpv=true -Dcplayer=false -Dbuild-date=false
  -Dd3d11=enabled -Dshaderc=enabled -Dspirv-cross=enabled
  -Dgl=disabled -Dvulkan=disabled -Degl-angle=disabled
  -Dlua=disabled -Djavascript=disabled -Dcplugins=disabled
  -Dzlib=enabled -Diconv=disabled -Duchardet=disabled
  -Dlcms2=disabled -Dlibarchive=disabled -Drubberband=disabled -Dzimg=disabled -Djpeg=disabled
  -Dlibcurl=disabled -Dvapoursynth=disabled -Dlibbluray=disabled -Dlibavdevice=disabled
  -Dsdl2-gamepad=disabled -Dopenal=disabled
  -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
)
(
  cd "$WORK/mpv"
  meson setup build --cross-file "$WORK/cross.meson" --prefix="$PREFIX" --libdir=lib --buildtype=release \
    --default-library=shared --prefer-static \
    -Dc_link_args="-static" -Dcpp_link_args="-static" \
    "${MPV_FLAGS[@]}"
  ninja -C build -j"$JOBS"
  "$HOST-strip" build/libmpv-2.dll
  cp build/libmpv-2.dll "$DIST/"
  mkdir -p "$DIST/include/mpv"
  cp include/mpv/*.h "$DIST/include/mpv/"
)

# The DLL must not need any other DLL that Windows does not have.
echo "imports of libmpv-2.dll:"
"$HOST-objdump" -p "$DIST/libmpv-2.dll" | grep "DLL Name" | sort -u | tee "$WORK/imports.txt"
if grep -Eiq "libgcc|libstdc|libwinpthread|libmpv" "$WORK/imports.txt"; then
  echo "error: libmpv-2.dll depends on a runtime DLL that is not part of Windows" >&2
  exit 1
fi

# --- licenses ---------------------------------------------------------
L="$DIST/licenses"
cp "$WORK/mpv/LICENSE.LGPL" "$L/mpv-LICENSE.LGPL"
cp "$WORK/mpv/Copyright" "$L/mpv-Copyright"
cp "$WORK/ffmpeg/COPYING.LGPLv2.1" "$L/FFmpeg-COPYING.LGPLv2.1"
cp "$WORK/ffmpeg/LICENSE.md" "$L/FFmpeg-LICENSE.md"
cp "$WORK/dav1d/COPYING" "$L/dav1d-COPYING"
cp "$WORK/zlib/LICENSE" "$L/zlib-LICENSE"
sed -n '1,/\*\//p' "$WORK/nv-codec-headers/include/ffnvcodec/dynlink_loader.h" > "$L/nv-codec-headers-LICENSE.txt"
cp "$WORK/libass/COPYING" "$L/libass-COPYING"
cp "$WORK/freetype/LICENSE.TXT" "$L/FreeType-LICENSE.TXT"
cp "$WORK/freetype/docs/FTL.TXT" "$L/FreeType-FTL.TXT"
cp "$WORK/fribidi/COPYING" "$L/FriBidi-COPYING"
cp "$WORK/harfbuzz/COPYING" "$L/HarfBuzz-COPYING"
cp "$WORK/libplacebo/LICENSE" "$L/libplacebo-LICENSE"
cp "$WORK/vulkan-headers/LICENSE.md" "$L/Vulkan-Headers-LICENSE.md"
cp "$WORK/shaderc/LICENSE" "$L/shaderc-LICENSE"
cp "$WORK/glslang/LICENSE.txt" "$L/glslang-LICENSE.txt"
cp "$WORK/spirv-tools/LICENSE" "$L/SPIRV-Tools-LICENSE"
cp "$WORK/spirv-headers/LICENSE" "$L/SPIRV-Headers-LICENSE"
cp "$WORK/spirv-cross/LICENSE" "$L/SPIRV-Cross-LICENSE"

{
  echo "libmpv (mpv $MPV_VERSION) for the WhiteCanvas \"mpv Player\" extension (Windows x64)"
  echo
  echo "License: GNU Lesser General Public License version 2.1 or later (see licenses/)."
  echo "Built with: FFmpeg $FFMPEG_VERSION, dav1d $DAV1D_VERSION, zlib $ZLIB_VERSION, nv-codec-headers $NVCODEC_VERSION,"
  echo "  libass $LIBASS_VERSION, FreeType $FREETYPE_VERSION, FriBidi $FRIBIDI_VERSION, HarfBuzz $HARFBUZZ_VERSION,"
  echo "  libplacebo $LIBPLACEBO_VERSION, shaderc $SHADERC_VERSION, SPIRV-Cross $SPIRV_CROSS_VERSION,"
  echo "  glslang $GLSLANG_VERSION, SPIRV-Tools $SPIRV_TOOLS_VERSION, SPIRV-Headers $SPIRV_HEADERS_VERSION,"
  echo "  Vulkan-Headers $VULKAN_HEADERS_VERSION (headers only)"
  echo
  echo "mpv meson options:"
  printf '  %s\n' "${MPV_FLAGS[@]}"
  echo
  echo "FFmpeg configure flags:"
  printf '  %s\n' "${FFMPEG_FLAGS[@]}" | sed "s|$PREFIX|<prefix>|g"
  echo
  echo "Source archives (sha256):"
  (cd "$SRC" && sha256sum ./*)
} > "$DIST/BUILDINFO.txt"

echo "done: $DIST"
ls -l "$DIST"
