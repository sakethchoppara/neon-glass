#!/usr/bin/env bash
# Builds the Neon Glass fork of linux-wallpaperengine (GPL-3.0, github.com/Almamu/linux-wallpaperengine) and installs
# it to ~/.local/lib/neon-glass/wallpaperengine for bin/neon-scene. The fork is upstream at the commit in
# patches/linux-wallpaperengine.base plus patches/linux-wallpaperengine.patch:
#   --record <file> / --record-seconds N   render N seconds at an exact 1/fps time step into an H.264 video
#   SIGUSR1 / SIGUSR2                      pause / resume rendering (checked 10 times a second while paused)
# Needs: cmake g++ and the -dev packages of glfw3 glew sdl2 ffmpeg mpv lz4 zlib pulseaudio fftw3 freetype glut
# wayland egl glm (Debian: liblz4-dev was the only one missing here). CEF (~1.5 GB) is downloaded by cmake.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
src="${1:-$HOME/workspace/linux-wallpaperengine}"
if [[ ! -d $src/.git ]]; then
  git clone https://github.com/Almamu/linux-wallpaperengine.git "$src"
  git -C "$src" checkout "$(cat "$here/patches/linux-wallpaperengine.base")"
fi
git -C "$src" submodule update --init --recursive --depth 1
git -C "$src" apply --check "$here/patches/linux-wallpaperengine.patch" 2>/dev/null && git -C "$src" apply "$here/patches/linux-wallpaperengine.patch"
cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release
make -C "$src/build" -j"$(nproc)"
dest="$HOME/.local/lib/neon-glass/wallpaperengine"; mkdir -p "$dest"
cd "$src/build/output"
cp -a linux-wallpaperengine liblinux-wallpaperengine-lib.so libcef.so libEGL.so libGLESv2.so libvk_swiftshader.so \
  vk_swiftshader_icd.json chrome-sandbox ./*.pak icudtl.dat v8_context_snapshot.bin locales "$dest/"
echo "installed to $dest"
