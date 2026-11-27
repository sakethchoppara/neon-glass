#!/usr/bin/env bash
# AI-upscale a video wallpaper with Real-ESRGAN (realesr-animevideov3, made for anime-style video) on the GPU.
# Makes a 4K master and a version at the screen's own size, which becomes the wallpaper.
#   tools/upscale-wallpaper.sh [video]     (default: the current meadow loop)
# Needs realesrgan-ncnn-vulkan in ~/.local/opt/realesrgan. Takes roughly 6-11 s per frame on the AMD iGPU,
# so a 10 s clip is about half an hour: best plugged in.
set -euo pipefail
src=${1:-$HOME/.local/share/neon-glass/wallpapers/live/meadow-loop.mp4}
ESR=$HOME/.local/opt/realesrgan
name=$(basename "${src%.*}"); name=${name%-loop}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$work/in" "$work/out" "$HOME/Videos"

fps=$(ffprobe -v error -select_streams v -show_entries stream=r_frame_rate -of csv=p=0 "$src")
ffmpeg -v error -i "$src" "$work/in/%05d.png"
echo "Upscaling $(ls "$work/in" | wc -l) frames to 4K (this takes a while)..."
(cd "$ESR" && ./realesrgan-ncnn-vulkan -i "$work/in" -o "$work/out" -n realesr-animevideov3 -s 2 -f png)

master="$HOME/Videos/$name-4k.mp4"
ffmpeg -v error -y -framerate "$fps" -i "$work/out/%05d.png" -c:v libx265 -preset slow -crf 18 -pix_fmt yuv420p -tag:v hvc1 -movflags +faststart "$master"
echo "4K master: $master"

# the wallpaper at the screen's own size (2560x1440 here): sharpest for this screen, cheapest to play.
# Frames are read before this point, so writing over the source catalog entry is safe.
size=$(kscreen-doctor -j | python3 -I -c 'import json,sys; o=[o for o in json.load(sys.stdin)["outputs"] if o.get("enabled")][0]; m=[m for m in o["modes"] if m["id"]==o["currentModeId"]][0]; print("%dx%d" % (m["size"]["width"], m["size"]["height"]))')
out="$HOME/.local/share/neon-glass/wallpapers/live/$name-loop.mp4"     # replaces the catalog entry
ffmpeg -v error -y -framerate "$fps" -i "$work/out/%05d.png" -vf "scale=${size/x/:}:flags=lanczos,format=yuv420p" -c:v libx264 -preset slow -crf 18 -movflags +faststart "$out"
ffmpeg -v error -y -ss 2 -i "$out" -frames:v 1 "${out%.mp4}.png"
echo "Wallpaper: $out"
# point both screens at it (it is already a seamless loop, so no re-encode)
url="file://$out"
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
  "desktops().forEach(d => { d.wallpaperPlugin = 'org.neonglass.video'; d.currentConfigGroup = ['Wallpaper', 'org.neonglass.video', 'General']; d.writeConfig('VideoUrl', '$url'); d.reloadConfig(); });" >/dev/null
kwriteconfig6 --file kscreenlockerrc --group Greeter --key WallpaperPlugin org.neonglass.video
kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group org.neonglass.video --group General --key VideoUrl "$url"
neon-theme --force >/dev/null; neon-theme --lock --force >/dev/null || true
echo "Set on the desktop and the lock screen."
