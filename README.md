# WhiteCanvas-mpv

The mpv library (`libmpv-2.dll`) that the [WhiteCanvas](https://github.com/WhiteCanvas-dev/WhiteCanvas) "mpv Player" extension loads to play videos the app cannot play by itself, and the scripts that build it.

The extension loads this library at run time as a separate file. It is not part of WhiteCanvas and is not covered by WhiteCanvas's terms. You can replace it with another build of libmpv that has the same interface.

## License

The library is licensed under the **GNU Lesser General Public License version 2.1 or later**. mpv is configured with `-Dgpl=false`, only the parts the extension needs are built in, and nothing under the GPL:

| Source | License | Used for |
|---|---|---|
| [mpv](https://mpv.io/) | LGPL 2.1 or later (with `-Dgpl=false`) | The player library. Direct3D 11 output only, no scripting |
| [FFmpeg](https://ffmpeg.org/) | LGPL 2.1 or later | File formats, built-in decoders, Direct3D 11 / DXVA2 decoding |
| [dav1d](https://code.videolan.org/videolan/dav1d) | BSD-2-Clause | AV1 decoding |
| [nv-codec-headers](https://github.com/FFmpeg/nv-codec-headers) | MIT | NVIDIA decoding (headers only) |
| [zlib](https://zlib.net/) | zlib License | Deflate data |
| [libass](https://github.com/libass/libass) | ISC | Subtitles |
| [FreeType](https://freetype.org/) | FreeType License | Subtitle fonts |
| [FriBidi](https://github.com/fribidi/fribidi) | LGPL 2.1 or later | Subtitle text direction |
| [HarfBuzz](https://harfbuzz.github.io/) | MIT | Subtitle text shaping |
| [libplacebo](https://code.videolan.org/videolan/libplacebo) | LGPL 2.1 or later | Required by mpv |
| [Vulkan-Headers](https://github.com/KhronosGroup/Vulkan-Headers) | Apache-2.0 OR MIT | Headers that libplacebo includes (Vulkan itself is not built in) |
| [shaderc](https://github.com/google/shaderc) | Apache-2.0 | Shader translation for Direct3D 11 |
| [glslang](https://github.com/KhronosGroup/glslang) | BSD-3-Clause and others (see its license file) | Used by shaderc |
| [SPIRV-Tools](https://github.com/KhronosGroup/SPIRV-Tools) | Apache-2.0 | Used by shaderc |
| [SPIRV-Headers](https://github.com/KhronosGroup/SPIRV-Headers) | MIT | Used by shaderc |
| [SPIRV-Cross](https://github.com/KhronosGroup/SPIRV-Cross) | Apache-2.0 | Shader translation for Direct3D 11 |

The versions are in [`versions.env`](versions.env). The license texts are in the `licenses/` folder of each release.

The build scripts in this repository are under the MIT License ([LICENSE](LICENSE)).

## Source code

Each [release](../../releases) contains the complete corresponding source of the library in it:

- every source archive the build used, exactly as downloaded (their sha256 is in `BUILDINFO.txt` and `SHA256SUMS.txt`)
- `WhiteCanvas-mpv-<tag>-build-scripts.tar.gz`: this repository at that tag (`build.sh`, `versions.env`, and the workflow)

None of the sources is modified.

## What is left out

To keep the library small and its license simple, these parts of mpv are not built in: the command-line player, Lua and JavaScript scripting, OpenGL and Vulkan output, network streaming helpers (yt-dlp, libcurl), disc playback, and character-set conversion of subtitles (subtitle files must be UTF-8).

## Building

On Linux with mingw-w64 (the posix-thread compilers), nasm, meson 1.3 or newer, ninja, cmake, pkg-config, python3, curl and xz:

```bash
./build.sh
```

The library is written to `out/dist/`. The [workflow](.github/workflows/build.yml) runs the same script on Ubuntu 24.04. Pushing a tag `v<mpv version>-<n>` (for example `v0.42.0-1`) publishes a release.
