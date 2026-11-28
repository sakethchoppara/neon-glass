#!/usr/bin/env bash
# Wallpaper Engine scenes -> live catalog videos. A scene is not a video: it is layers, effects and shaders that
# Wallpaper Engine draws live, so it has to be rendered and recorded. This uses linux-wallpaperengine
# (GPL-3.0, github.com/Almamu/linux-wallpaperengine) only as a recorder, never as a live wallpaper.
#   tools/scene-to-video.sh <workshop id | part of the title>...    e.g.  tools/scene-to-video.sh luffy 3461738348
#   tools/scene-to-video.sh --list                                  subscribed scenes
# First run: builds the latest linux-wallpaperengine plus patches/linux-wallpaperengine.patch (adds --record) into
# ~/.local/lib/neon-glass/wallpaperengine (1.5 GB; the 3.6 GB source and build are deleted afterwards). ~15 min.
# Needs: cmake g++ git and the -dev packages of glfw3 glew sdl2 ffmpeg mpv lz4 zlib pulseaudio fftw3 freetype glut
# wayland egl glm. Each scene is unpacked to a temporary folder with its mouse-driven effects switched off (a
# video has no mouse, so they can only add a frozen distortion: depth parallax smeared Luffy's hand) and its live
# clocks and dates hidden (script-driven text would show the recording's time forever), recorded for
# 20 s at 30 fps on the Radeon (Mesa only), then neon-wallpaper --catalog (fit, crop, seamless loop), named after
# its title.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
WE="$HOME/.local/lib/neon-glass/wallpaperengine"
LIVE="${XDG_DATA_HOME:-$HOME/.local/share}/neon-glass/wallpapers/live"

build() {
  local src="${XDG_CACHE_HOME:-$HOME/.cache}/neon-glass/linux-wallpaperengine"
  rm -rf "$src"; mkdir -p "$(dirname "$src")"
  git clone -q --depth 50 https://github.com/Almamu/linux-wallpaperengine.git "$src"
  if ! git -C "$src" apply --check "$here/patches/linux-wallpaperengine.patch" 2>/dev/null; then
    # the latest code moved under the patch: fall back to the commit it was made for
    echo "the patch does not fit the latest code; using $(cut -c1-7 "$here/patches/linux-wallpaperengine.base")" >&2
    git -C "$src" fetch -q --depth 1 origin "$(cat "$here/patches/linux-wallpaperengine.base")"
    git -C "$src" checkout -q FETCH_HEAD
  fi
  git -C "$src" submodule update -q --init --recursive --depth 1
  git -C "$src" apply "$here/patches/linux-wallpaperengine.patch"
  cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release >/dev/null
  make -C "$src/build" -j"$(nproc)" >/dev/null
  rm -rf "$WE"; mkdir -p "$WE"
  cp -a "$src/build/output/." "$WE/"          # everything: the libraries it links change between versions
  # bundled libraries (kissfft, ...) are built elsewhere in the tree and linked from there
  find "$src/build" -path "$src/build/output" -prune -o -name "*.so*" \( -type f -o -type l \) -exec cp -a {} "$WE/" \;
  # keep the build if anything is missing or would still load from it, so the copy can be fixed without another build
  bad=$(cd "$WE" && LD_LIBRARY_PATH="$WE" ldd ./linux-wallpaperengine | grep -E "not found|$src" || true)
  if [[ -n $bad ]]; then
    echo "$bad" >&2
    echo "the recorder is missing libraries; the build is kept in $src" >&2; exit 1
  fi
  rm -rf "$src"
  echo "recorder installed in $WE"
}

# "<folder>\t<name>\t<title>" for every subscribed scene
scenes() {
  local ws lib
  ws=$(dirname "$(readlink -f ~/.steam/steam/steamapps/libraryfolders.vdf)")
  for lib in $(grep -h '"path"' "$ws/libraryfolders.vdf" | cut -d'"' -f4); do
    for pj in "$lib"/steamapps/workshop/content/431960/*/project.json; do
      [[ -f $pj ]] && python3 -I -c 'import json,sys,re,os
p=json.load(open(sys.argv[1])); d=os.path.dirname(sys.argv[1])
if str(p.get("type","")).lower()!="scene": sys.exit()
t=(p.get("title") or "").strip(" |"); n=re.sub(r"[^a-z0-9]+","-",t.lower()).strip("-") or os.path.basename(d)
print(d+"\t"+n+"\t"+t)' "$pj"
    done
  done
}

[[ $# -gt 0 ]] || { sed -n '5,6p' "$0" | sed 's/^# *//'; exit 1; }
if [[ $1 == --list ]]; then scenes | awk -F'\t' '{ n = split($1, p, "/"); printf "%-12s %s\n", p[n], $3 }'; exit 0; fi
[[ -x $WE/linux-wallpaperengine ]] || { echo "building the recorder (first run, ~15 min)"; build; }

for want in "$@"; do
  found=0
  while IFS=$'\t' read -r dir name title; do
    [[ ${dir##*/} == "$want" || ${title,,} == *"${want,,}"* ]] || continue
    found=1
    assets="${dir%/workshop/content/431960/*}/common/wallpaper_engine/assets"
    rec=$(mktemp --suffix=.mp4); log=$(mktemp); work=$(mktemp -d)
    echo "recording: $title"
    # unpack the scene's package (scene.pkg, or <file>.pkg for project.json's "file", e.g. gifscene.pkg; PKGV: name,
    # offset and length per file) and hide the mouse-driven effects; a scene that fails is skipped, not the batch
    cp "$dir/project.json" "$work/"
    if ! python3 -I - "$dir" "$work" <<'PY'
import json, os, struct, sys
src, out = sys.argv[1], sys.argv[2]
BROKEN = ("workshop/2812601803/tone_mapping",)  # ponytail: found by hand; add any effect that blanks a layer
main = json.load(open(os.path.join(src, "project.json"))).get("file") or "scene.json"
data = open(os.path.join(src, os.path.splitext(main)[0] + ".pkg"), "rb").read(); p = 0
def text():
    global p
    n = struct.unpack_from("<I", data, p)[0]; p += 4; v = data[p:p + n]; p += n; return v.decode("utf-8")
text(); count = struct.unpack_from("<I", data, p)[0]; p += 4
files = []
for _ in range(count):
    name = text(); off, ln = struct.unpack_from("<II", data, p); p += 8; files.append((name, off, ln))
for name, off, ln in files:
    f = os.path.join(out, name); os.makedirs(os.path.dirname(f), exist_ok=True)
    open(f, "wb").write(data[p + off:p + off + ln])
scene = os.path.join(out, main); d = json.load(open(scene))
for o in d.get("objects", []):
    for e in o.get("effects", []) or []:
        if "depthparallax" in str(e.get("file", "")): e["visible"] = False; print("  without depth parallax (mouse-driven)")
        # shaders linux-wallpaperengine cannot compile: the whole layer vanishes (Michael Scofield came out grey)
        if any(b in str(e.get("file", "")) for b in BROKEN): e["visible"] = False; print("  without", e["file"], "(does not compile)")
    # an audio visualiser has no sound to follow in a video: a flat line
    if any("audio" in str(e.get("file", "")) for e in o.get("effects", []) or []):
        o["visible"] = False; print("  without audio visualiser:", o.get("name"))
    # text driven by a script is a live clock or date: frozen in a video it shows the wrong time
    if isinstance(o.get("text"), dict) and "script" in o["text"]:
        o["visible"] = False; print("  without live text:", o.get("name"))
json.dump(d, open(scene, "w"))
PY
    then echo "cannot unpack: $title" >&2; rm -rf "$rec" "$log" "$work"; continue; fi
    if ! ( cd "$WE" && LD_LIBRARY_PATH="$WE" __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json __GLX_VENDOR_LIBRARY_NAME=mesa \
      ./linux-wallpaperengine --assets-dir "$assets" --silent --fps 30 --window 0x0x2x2 \
        --record "$rec" --record-seconds 20 "$work" ) </dev/null >"$log" 2>&1 || [[ ! -s $rec ]]; then
      echo "recording failed: $title" >&2; grep -v xkbcommon "$log" | tail -5 >&2; rm -rf "$rec" "$log" "$work"; continue
    fi
    rm -rf "$log" "$work"
    # recorded frames are exact: skip the stutter fix (slow scenes would look like repeated frames)
    NEON_EXACT_FRAMES=1 neon-wallpaper "$rec" --catalog --name "$name" </dev/null
    rm -f "$rec"
  done < <(scenes)
  (( found )) || echo "no subscribed scene matches: $want" >&2
done
neon-theme --lock --force >/dev/null 2>&1 || true
