#!/usr/bin/env bash
# Installs the Neon Glass lock screen for the current user, without touching system files.
# Plasma's screen locker loads lockscreen/LockScreen.qml from the desktop shell package
# (org.kde.plasma.desktop). A per-user copy in ~/.local/share takes precedence, so this copies the system
# package there (links are refused: KPackage treats a link outside the package as path traversal) and
# swaps only the lock screen's own two files for ours, plus the icons and the colours. The desktop itself
# is unchanged. A copy goes stale when Plasma updates, so --if-stale (run by the shell at login) recopies
# it whenever the system package has changed.
#   install-lockscreen.sh              install, or refresh after changing the lock screen
#   install-lockscreen.sh --if-stale   only if Plasma's package changed since the last install
#   install-lockscreen.sh --remove     back to Plasma's own lock screen
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYS=/usr/share/plasma/shells/org.kde.plasma.desktop
DST="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/shells/org.kde.plasma.desktop"

STAMP="${XDG_DATA_HOME:-$HOME/.local/share}/neon-glass/lockscreen.source"
sysver=$(find "$SYS" -type f -printf '%T@\n' | sort -n | tail -1)   # newest file in Plasma's package
if [[ ${1:-} == --if-stale ]]; then
  [[ -d $DST && -f $STAMP && $(cat "$STAMP") == "$sysver" ]] && exit 0
  [[ -d $DST ]] || exit 0          # not installed: nothing to refresh
fi

rm -rf "$DST"
[[ ${1:-} == --remove ]] && { rm -f "$STAMP"; echo "Removed the Neon Glass lock screen"; exit 0; }
[[ -d $SYS/contents/lockscreen ]] || { echo "No Plasma lock screen at $SYS" >&2; exit 1; }

mkdir -p "$(dirname "$DST")" "$(dirname "$STAMP")"
cp -r "$SYS" "$DST"
cp "$REPO/lockscreen/LockScreen.qml" "$REPO/lockscreen/LockScreenUi.qml" "$DST/contents/lockscreen/"
# the shell's line icons as SVG files in three tones (the greeter refuses data: URLs)
python3 -I - "$REPO/shell/Icons.js" "$DST/contents/lockscreen/icons" <<'PY'
import os, re, sys
src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
paths = dict(re.findall(r"^\s*(\w+): '(.*)',?$", open(src).read(), re.M))
for name in ("batt", "plug", "prev", "next", "play", "pause"):
    for tone, col in (("ink", "#f5f5f5"), ("ink2", "#9b9b9b"), ("dark", "#0a0a0a")):
        inner = paths[name].replace("STROKE", col)
        svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="%s" '
               'stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">%s</svg>' % (col, inner))
        open(os.path.join(out, "%s-%s.svg" % (name, tone)), "w").write(svg)
PY
printf '%s' "$sysver" > "$STAMP"

# colours from the lock screen's own wallpaper (lime until neon-theme has run)
if command -v neon-theme >/dev/null || [[ -x $REPO/bin/neon-theme ]]; then
  "$REPO/bin/neon-theme" --lock --force >/dev/null || true
fi
[[ -f $DST/contents/lockscreen/colors.js ]] ||
  printf '.pragma library\nvar accent = "#c8ff2e";\nvar glass = "#9e0e0e0e";\n' > "$DST/contents/lockscreen/colors.js"
echo "Installed the Neon Glass lock screen ($DST)"
