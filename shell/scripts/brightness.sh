#!/bin/sh
# Prints the built-in screen's brightness in percent each time KDE changes it.
d=/org/kde/ScreenBrightness/display0
max=$(qdbus6 org.kde.ScreenBrightness $d org.kde.ScreenBrightness.Display.MaxBrightness 2>/dev/null)
[ -n "$max" ] && [ "$max" -gt 0 ] || exit 0
# a plain read loop: mawk buffers its input, which would hold the lines back
dbus-monitor --session "type='signal',interface='org.kde.ScreenBrightness',member='BrightnessChanged'" |
while read -r kind value _; do
  [ "$kind" = int32 ] && echo $(( (value * 100 + max / 2) / max ))
done
