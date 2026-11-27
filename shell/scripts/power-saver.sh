#!/bin/sh
# Power saver for the island's System tab.
#   power-saver.sh on    KDE power profile "power-saver"; built-in screen to 60 Hz at the same resolution
#   power-saver.sh off   the power profile and screen refresh rate it had before
# The previous mode and profile are kept in ~/.local/share/neon-glass/power-saver.{mode,profile}.
STATE="${XDG_DATA_HOME:-$HOME/.local/share}/neon-glass/power-saver.mode"
PROFILE="${STATE%.mode}.profile"
P="org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement/Actions/PowerProfile org.kde.Solid.PowerManagement.Actions.PowerProfile"

# prints "<output> <mode id to switch to> <current mode id>" for the built-in screen
pick() {
  kscreen-doctor -j 2>/dev/null | python3 -I -c '
import json, sys
want, saved = sys.argv[1], sys.argv[2]
for o in json.load(sys.stdin)["outputs"]:
    if not o.get("enabled") or not o["name"].startswith("eDP"): continue
    cur = next(m for m in o["modes"] if m["id"] == o["currentModeId"])
    same = [m for m in o["modes"] if m["size"] == cur["size"]]
    if want == "on":
        target = min(same, key=lambda m: abs(m["refreshRate"] - 60))
    else:
        target = next((m for m in o["modes"] if m["id"] == saved), None) or max(same, key=lambda m: m["refreshRate"])
    print(o["name"], target["id"], cur["id"])
    break
' "$1" "$(cat "$STATE" 2>/dev/null)"
}

set -- "$1" $(pick "$1")
case "$1" in
  on)
    [ -f "$PROFILE" ] || qdbus6 $P.currentProfile > "$PROFILE" 2>/dev/null
    qdbus6 $P.setProfile power-saver >/dev/null 2>&1
    [ -n "$2" ] && { [ "$3" != "$4" ] && printf '%s' "$4" > "$STATE"; kscreen-doctor "output.$2.mode.$3" >/dev/null 2>&1; }
    ;;
  off)
    qdbus6 $P.setProfile "$(cat "$PROFILE" 2>/dev/null || echo balanced)" >/dev/null 2>&1
    [ -n "$2" ] && kscreen-doctor "output.$2.mode.$3" >/dev/null 2>&1
    rm -f "$STATE" "$PROFILE"
    ;;
esac
