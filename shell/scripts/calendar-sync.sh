#!/bin/sh
# Calendar sync for the island: downloads every calendar link saved in KDE Wallet (folder neon-glass, entries
# named ical* or google-cal*: Google's "secret address in iCal format"), syncs iCloud with vdirsyncer if it is
# set up, then rebuilds ~/.local/share/neon-glass/events.json. Run by the shell every 15 minutes.
D="${XDG_DATA_HOME:-$HOME/.local/share}/neon-glass/calendar"
mkdir -p "$D/links"
for name in $(kwallet-query -l -f neon-glass kdewallet 2>/dev/null | grep -E '^(ical|google-cal)'); do
  url=$(kwallet-query -r "$name" -f neon-glass kdewallet 2>/dev/null)
  case "$url" in https://*) curl -sf --max-time 30 -o "$D/links/$name.ics.new" "$url" && mv "$D/links/$name.ics.new" "$D/links/$name.ics" ;; esac
done
[ -f "$HOME/.config/vdirsyncer/config" ] && command -v vdirsyncer >/dev/null && vdirsyncer sync >/dev/null 2>&1
exec python3 -I "$(dirname "$0")/calendar.py" "$D"
