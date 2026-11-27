#!/usr/bin/env bash
# Build Quickshell (the toolkit the Neon Glass shell is written in) into ~/.local, no root needed
# once the build dependencies are installed. Tested on Debian 13 with KDE Plasma 6.3.
#
# Debian / Ubuntu build dependencies:
#   sudo apt install cmake ninja-build pkg-config git qt6-base-dev qt6-base-private-dev qt6-declarative-dev \
#     qt6-declarative-private-dev qt6-shadertools-dev qt6-wayland-dev qt6-wayland-private-dev qt6-svg-dev \
#     spirv-tools libcli11-dev libjemalloc-dev libwayland-dev libdrm-dev libgbm-dev libpipewire-0.3-dev \
#     libpam0g-dev libpolkit-agent-1-dev libglib2.0-dev qml6-module-qtquick-shapes qml6-module-qtquick-effects \
#     qml6-module-qt5compat-graphicaleffects cava playerctl fastfetch chafa
set -euo pipefail

VERSION="${QUICKSHELL_VERSION:-v0.3.2}"
SRC="$HOME/.local/src"
mkdir -p "$SRC"

# Quickshell 0.3 needs wayland-protocols newer than Debian 13 ships (1.44); use a private copy
WP="$SRC/wayland-protocols"
if [[ ! -f $WP/staging/ext-background-effect/ext-background-effect-v1.xml ]]; then
  rm -rf "$WP"
  git clone -q --depth 1 --branch 1.47 https://gitlab.freedesktop.org/wayland/wayland-protocols.git "$WP"
fi
mkdir -p "$SRC/pc"
printf '%s\n' "pkgdatadir=$WP" "Name: Wayland Protocols" "Description: newer copy for building Quickshell" "Version: 1.47" \
  > "$SRC/pc/wayland-protocols.pc"

QS="$SRC/quickshell"
rm -rf "$QS"
git clone -q --depth 1 --branch "$VERSION" https://github.com/quickshell-mirror/quickshell "$QS"
cd "$QS"
PKG_CONFIG_PATH="$SRC/pc${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" cmake -GNinja -B build \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_INSTALL_PREFIX="$HOME/.local" \
  -DCRASH_HANDLER=OFF -DDISTRIBUTOR="neon-glass (source build)"
cmake --build build -j"$(nproc)"
cmake --install build
"$HOME/.local/bin/qs" --version
echo "Quickshell installed to ~/.local/bin (make sure it is on your PATH), then run ./install.sh"
