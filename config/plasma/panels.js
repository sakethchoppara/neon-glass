// Neon Glass panel layout for Plasma 6 (run through plasmashell's evaluateScript).
// Replaces every existing panel with:
//   top     one floating bar: workspaces (left), clock (centre), system tray (right)
//   bottom  floating dock: launcher + icons-only task manager
// Plasma stacks panels that share an edge, so the separate pills of the design come later
// from Quickshell (island + tray pill); until then the top is a single bar.
// install.sh backs up the old layout first; restore.sh puts it back.

for (const p of panels()) p.remove();

function bar(location, height, lengthMode, widgets) {
  const p = new Panel();
  p.location = location;
  p.height = height;
  p.floating = true;
  p.hiding = "none";
  p.lengthMode = lengthMode;
  p.alignment = "center";
  p.opacity = "translucent";
  for (const w of widgets) p.addWidget(w);
  return p;
}

const top = bar("top", 34, "fill", ["org.kde.plasma.pager", "org.kde.plasma.panelspacer", "org.kde.plasma.digitalclock",
                                     "org.kde.plasma.panelspacer", "org.kde.plasma.systemtray"]);
for (const w of top.widgets()) {
  if (w.type === "org.kde.plasma.digitalclock") {
    w.currentConfigGroup = ["Appearance"];
    w.writeConfig("showDate", true);
    w.writeConfig("dateDisplayFormat", "BesideTime");
    w.writeConfig("use24hFormat", 2);
  }
}

const dock = bar("bottom", 60, "fit", ["org.kde.plasma.kickoff", "org.kde.plasma.icontasks"]);
for (const w of dock.widgets()) {
  if (w.type === "org.kde.plasma.icontasks") {
    w.currentConfigGroup = ["General"];
    w.writeConfig("launchers", [
      "applications:org.kde.dolphin.desktop",
      "applications:firefox-esr.desktop",
      "applications:google-chrome.desktop",
      "applications:org.kde.konsole.desktop",
      "applications:spotify.desktop",
      "applications:systemsettings.desktop",
    ]);
    w.writeConfig("indicateAudioStreams", true);
    w.writeConfig("iconSpacing", 2);
  }
}
