# Neon Glass: project context

Updated as work happens. Read this first when picking the project up again.

## Right now

- **Wallpapers (2026-11-28):** all reels upscaled overnight on the RTX and added; the catalog has 65 videos. To do:
  - The user is to **unsubscribe** the 16 recorded Wallpaper Engine scenes in Steam (Nature's quiet morning, Shark tail, Alpine Village, Cozy LoFi Shop, Backstreet Lofi, Chilling on a summer day, Luffy, Basketball Court, Abandoned classroom, katana, Zoro sleeping, Dark fantasy, Haikyuu, Warrior Eternal, 夏天海边小店 3508931462, 夏日-大海-海滨 3748486444). Then delete the leftover folders (~1.6 GB). Michael Scofield (3740847613) is now recorded too (crowned-knight-red-cape), so it can go as well: 17 in all. The videos stay subscribed.
  - Optional: crop the small creator watermarks on pain-rinnegan and spider-man-resting-in-grass.
- Dock and island hover behaviour tested end to end with a virtual mouse (`tools/vmouse.py`) on 2026-11-26. Passed:
  - dock reveal from the bottom edge, and the window list on hover (stays open when you move into it)
  - click to focus, minimise or restore; the right-click menu; hiding when the pointer leaves
  - island reveal from the top edge right above it (not elsewhere), hover to open, hiding when the pointer leaves

## Done

### Design
- **Mockup:** `design/neon-glass.html`, also published as https://claude.ai/artifact/EBZr678ghdJdvtSk4FQq2q
- **Desktop:** floating pills, the dynamic island, the battery and notification pill, the dock, the Alt+Space launcher, and the glass terminal with fastfetch.
- **Lockscreen:** Pixel Sakura login style; the wallpaper blurs only while the login is open.
- **Wallpapers:** colours come from the wallpaper. Home and Lock can have separate wallpapers, still or live.
- **Fonts:** Pixelify Sans everywhere, with VT323 in the terminal.

### Built and applied on this machine
- **Colours from the wallpaper (2026-11-26):** `bin/neon-theme` runs matugen 4.2.0 (a release binary in `~/.local/bin`) on the desktop wallpaper. It uses the wallpaper's own most vivid colour as the accent (lightened only if contrast on dark is below 4.5), and the wallpaper's darkest tone at 62% as the glass tint. It writes `~/.local/share/neon-glass/theme.json`, which `Theme.qml` follows live, and sets Plasma's accent with `plasma-apply-colorscheme --accent-color`. The shell reruns it whenever Plasma rewrites its applet config (a wallpaper change); a stamp file skips the work when the wallpaper is the same. Current: Spider-Man wallpaper, accent #eb462d. Not yet themed from it: Konsole colours, fastfetch, and the lock screen (which has its own wallpaper).
- **Real glass blur (2026-11-26):** `plugin/` is a tiny QML module, `NeonGlass.Blur`. `Blur.set(window, [{x,y,w,h,r}])` asks KWin's own blur effect, through KDE's blur protocol, to blur exactly those rounded shapes. The island and the dock (plus its window list) send their shape whenever it changes, and the glass is now 50% opaque. It is installed to `~/.local/lib/qml`, and the shell starts with `QML_IMPORT_PATH` pointing there (autostart and `install.sh`). Better Blur (`kwin-effects-forceblur` v1.3.6) was built in `~/.local/src` but is **not installed**: it blurs whole surface rectangles, which can't follow the island's changing shape.
- **Repo:** `~/workspace/neon-glass`, branch `main`, public at https://github.com/sakethchoppara/neon-glass (first push 2026-11-27). Personal details (accounts, calendar links, downloaded clips) stay out of git; keep it that way before each push.
- **`install.sh`:** backs up everything it changes first. The first backup, `~/.local/share/neon-glass/backups/20261125-014157.tar.gz`, is the setup from before Neon Glass.
- **`restore.sh`:** goes back to that first backup. `--latest` undoes only the last install run.
- **System settings:**
  - Fonts: static Pixelify Sans weights and VT323.
  - Colours: the Neon Glass scheme, a lime accent, Breeze Dark.
  - Wallpaper: the neon ring, on the desktop and the lock screen.
  - KWin blur: turned on.
- **Konsole:** the Neon Glass profile (VT323, see-through background, neon cursor) runs `neon-fetch` when it opens. `neon-fetch` is fastfetch with a logo that alternates between pixel Luffy and the pixel straw hat, pre-rendered with chafa.
- **Quickshell v0.3.2:** built into `~/.local` by `tools/build-quickshell.sh`.
- **Neon Glass shell** (`shell/`, linked to `~/.config/quickshell/neon-glass`, starts at login, replaces Plasma's panels):
  - **Workspaces pill: removed 2026-11-26.** The desktop dots now sit at the right end of the dock, only when there is more than one desktop (click or scroll to switch, through KWin over D-Bus).
  - **Dynamic island (polished 2026-11-26, laptop-island style):** one shape with a spring between three states. Pages fade, blur and scale; the album art grows from the pill into the Media tab.
    - **Rest:** a small 38px pill with the time, plus art and equaliser while music plays, an orange dot while the mic is in use, and a moon for Focus.
    - **Alerts (about 2.5 s):** volume, brightness, charging or unplugged, low battery (20, 10 and 5%), Bluetooth connected, Caps Lock, screenshot saved (click to open), mic in use, Focus. Plasma's own volume and brightness pop-up is hidden by `kwin/covered.js`.
    - **Open:** opens after 250 ms of hover, or straight away on click. Tabs: Media (wavy seek bar, controls, volume, click the cover to raise the player), Calendar, System (CPU graph, meters, toggles) and Shelf (drop files on the island, drag them out, click to open, persisted in `~/.local/share/neon-glass/shelf.json`).
    - **Gestures:** scroll for volume, a sideways swipe for previous/next, Esc closes after a click inside, leaving closes it.
    - **Calendar (2026-11-27):** calendars can come from Google (each calendar's secret iCal address) and from iCloud (CalDAV through vdirsyncer).
      - **Secrets:** KDE Wallet folder `neon-glass` holds `apple-pass` (iCloud app-specific password, used by vdirsyncer: `~/.config/vdirsyncer/config`, read-only, iCloud → `~/.local/share/neon-glass/calendar/`) and `ical-link`, `ical-link-2` (secret Google iCal addresses). Add more Google calendars as wallet entries named `ical*` or `google-cal*`. kwallet-query can't create folders; the folder was made over D-Bus.
      - **Sync:** `shell/scripts/calendar-sync.sh` (every 15 minutes, `qs ipc -c neon-glass call shell syncCalendar`) downloads those links, runs vdirsyncer, then `calendar.py` writes `events.json` (the next 14 days, repeats expanded, cancelled instances dropped, time zones converted).
      - **Island:** the Calendar tab lists the next 3 events and dots days with events in the month grid; the resting pill shows "in 12m · title" within the hour; an alert fires 5 minutes before, and shows through Focus and fullscreen apps (level "critical").
      - **Details (2026-11-27):** click any day (any month) for its agenda, then an event for its details: when and which calendar (the calendar's own X-WR-CALNAME), location, the full description (scrolls), link buttons (Meet, Zoom, Teams and the like are pulled from the description; "Open the email" for events made from Gmail; Google's boilerplate links and lines dropped), attachments, organiser and attendees. `events.json` now spans 60 days back to 180 days ahead.
      - **IPC (testing):** `island calendarDay <days from today>`, `island calendarEvent <index>`.
    - **Live wallpaper (2026-11-26):** `wallpaper/org.neonglass.video` is a small Plasma wallpaper plugin (QtMultimedia, hardware decoding through VA-API). It plays a video muted and looping, with a .png still beside it. It's used on both the desktop and the lock screen; current is `~/.local/share/neon-glass/wallpapers/meadow-loop.mp4`, from a clip the user downloaded (kept out of git), rotated upright with a 1 s loop crossfade.
      - **`bin/neon-wallpaper <file> [--desktop|--lock|--both] [--rotate ccw|cw]`:** sets images or videos and re-encodes videos.
      - **Live catalog:** `~/.local/share/neon-glass/wallpapers/live/` holds `*-loop.mp4` and `.png` pairs. `neon-wallpaper <video> --catalog` adds one; `neon-wallpaper --random` sets a different random one on both screens (only while a live wallpaper is in use). The shell runs it every N minutes, N from `~/.local/share/neon-glass/shuffle-minutes` (default 10 if the file is missing; set to **15** by the user on 2026-11-27).
      - **Shuffle bag (2026-11-27):** no video repeats until every catalog video has played. Played videos this round are kept in `~/.local/share/neon-glass/shuffle-played`; when all have played, a new round starts, never with the one on screen. Tested: 20 distinct picks, then a new round.
      - **Lock screen:** it shuffles by itself while locked (the greeter reads its wallpaper only at lock time). `neon-theme --lock` writes the catalog with each video's colours (cached in `colour-cache.json`), the interval and the played list into `colors.js`; LockScreenUi crossfades two Video players and follows each video's accent.
      - **Safety:** if authentication succeeds without a prompt, the lock screen waits for Enter or a double-click instead of unlocking by itself, as Plasma does.; `qs ipc -c neon-glass call shell nextWallpaper` skips now. Catalog (2026-11-26): meadow, Madara (silver surfer), Luffy silhouette, Oni (Ghost of the Blade), Autumn tree (Ghost of Tsushima). The moewalls clips are already seamless loops, so they are kept as is; Luffy got a 0.75 s crossfade. Tested: a skip switched both screens and their colours.
      - **Meadow upscale (2026-11-26):** `tools/upscale-wallpaper.sh` runs Real-ESRGAN (`~/.local/opt/realesrgan`, realesr-animevideov3 ×2, Vulkan on the AMD iGPU, about 6.5 s per frame; the NVIDIA GPU is unusable until its driver is fixed). It kept a 4K master at `~/Videos/meadow-4k.mp4` and replaced the catalog meadow with a 2560×1440 version.
      - **16 more videos (2026-11-27):** added from `~/Downloads` (4K wallpaper-site clips), all successful; the catalog now has 21 videos (418 MB). Names are cleaned of site tags, resolution suffixes and numeric prefixes.
      - **Encoder (`neon-wallpaper`):** encodes at the screen's size (2560×1440) and the source frame rate up to 60, and crossfades only when the first and last frames differ (mean difference ≥ 2.5).
      - **Colours:** `neon-theme` reads a video wallpaper's still. The accent picker takes the most vivid third of the wallpaper's most common vivid hue (meadow: #8d914c olive, ring: #c8ff2e, Spider-Man: #d94942).
      - **Pausing:** the video pauses while a window fills the screen (`neon-glass filled=0|1` from the KWin script) or in power saver; the shell writes the plugin's `Paused` key through plasmashell's evaluateScript after 1 s of settling. Tested: plays on an empty desktop, pauses behind maximised windows. **Per screen (2026-12-04):** `filled=` lists the covered screens by their top-left corner ("0,0 2227,0"), and each Plasma desktop pauses only if its own screen is listed, so a free screen keeps playing. Checked with HDMI-A-1 + eDP-1: paused behind a window on HDMI, still playing on the laptop.
    - **Lock screen (2026-11-26):** `lockscreen/` holds our `LockScreen.qml` and `LockScreenUi.qml` for Plasma's screen locker (Quickshell can't lock on KWin 6.3).
      - **How it's installed:** `lockscreen/install-lockscreen.sh` copies Plasma's desktop shell package to `~/.local/share/plasma/shells/org.kde.plasma.desktop` and swaps in our two files. Links are refused, because KPackage treats a link outside the package as path traversal. It also writes the icons as SVG files (the greeter blocks `data:` URLs) and `colors.js`. The shell reruns it with `--if-stale` at login, so the copy is refreshed after a Plasma update.
      - **Design:** at rest the wallpaper stays sharp, with a big pixel clock (accent colon blinking), the date, a battery pill, now playing and a hint. Any key, click or real pointer movement brings the login: the wallpaper blurs (FastBlur), the clock lifts, the username shows in spaced capitals, and the password line shows ■ echo with a fading block cursor. Errors appear in red capitals with a short damped shake, and there are ✦ Sleep / Hibernate / Switch user actions. Unlocking fades to "WELCOME BACK". Esc goes back to rest; after 12 s with an empty field it hides itself. Password typing is shared across screens (PasswordSync).
      - **Colours:** `neon-theme --lock` reads the lock wallpaper (kscreenlockerrc) and writes `colors.js`; the shell reruns it when kscreenlockerrc changes.
      - **Accent picker:** it now takes the most common hue among the wallpaper's vivid pixels (matugen averaged the thin neon ring into a dull green).
      - **Neon-ring wallpaper:** it was rendering its ring yellow (the additive layers clipped the red channel). `tools/make-wallpaper.py` now uses "lighter" for the halo and line, so the ring is exactly #c8ff2e.
      - **Testing:** `kscreenlocker_greet --testing` runs it without locking. `tools/vmouse.py` can now type too (`type`, `key enter|esc|backspace`).
    - **Terminal colours (2026-11-27):** `bin/neon-terminal-colors` (run by neon-theme on every wallpaper change) writes Konsole's NeonGlass.colorscheme from the repo's palette, with each hue nudged toward the accent (half the way, at most 18°, greys untouched, so red stays red) and the background set to the wallpaper's dark tone. It also sets the profile's cursor and fastfetch's labels, title and logo colour 1 to the accent (`38;2;r;g;b`). New Konsole tabs and windows pick it up. matugen's base16 palette was unusable here (its "red" was near black).
    - **Walls tab (2026-11-27):** the live catalog in the island as a scrolling 4-wide grid of stills with names.
      - **Using it:** pick Desktop, Lock or Both, then click a thumbnail to set it (`neon-wallpaper <loop> --desktop|--lock|--both`). The ones on screen carry an accent outline and DESKTOP / LOCK badges, read live from appletsrc and kscreenlockerrc.
      - **Controls:** **Next ›** skips; the **Shuffle** button turns shuffling on (at the last interval) or off (writes 0 to `shuffle-minutes`, which the lock screen respects too); **+ Add video** opens kdialog, then converts the file into the catalog; × moves a video and its still to the Trash (`gio trash`).
      - **Tabs:** they are compact now, showing only an icon (and a count) until active, to fit seven.
      - **Tested:** clicking a thumbnail set both screens and their colours.
    - **Launcher (2026-11-27):** `shell/Launcher.qml`, opened with **Alt+Space or Alt+F2** (KWin script shortcuts; KRunner's `_launch` was unregistered and set to `none` in kglobalshortcutsrc) or the dock's grid button. A full-screen dim, a frosted panel, and a 26px search.
      - **Finds:** apps (fuzzy on name, generic name, keywords and description, boosted by how often you open them: `~/.local/share/neon-glass/launcher.json`), commands (lock, sleep, log out, restart, shut down, Wi-Fi, Bluetooth, Focus, power saver, next wallpaper, clipboard, calendar, screenshot), maths (digits and operators only; Enter copies the answer) and a DuckDuckGo search row.
      - **Keys:** ↑↓ and Tab move, Enter opens, Esc or a click outside closes.
      - **Tested** with the virtual keyboard: "fire" puts Firefox first, `120/4-5` copied 25. IPC: `qs ipc -c neon-glass call launcher toggle`.
    - **Clipboard history (2026-11-27):** a Clips tab in the island. `wl-paste --type text --watch` (needs `wl-clipboard`) feeds the last 50 texts, newest first, kept in memory only; entries marked sensitive by a password manager are skipped. Click copies again (wl-copy), × removes, Clear empties. **Alt+V and Meta+V** open it: KWin owns global shortcuts, so `kwin/covered.js` registers them (`registerShortcut`) and prints `neon-glass key=clipboard`, which Services turns into a `shortcut` signal. Alt+V was freed by unregistering Plasma's dead `plasmashell/show-on-mouse-pos` action over D-Bus.
    - **Notifications (2026-11-26):** the shell is the notification server (`NotificationServer` in Services.qml; nothing else owned `org.freedesktop.Notifications` after Plasma's panels went).
      - **Card:** each notification opens the island as a 480px card with the app icon or image, the app name, the title, two lines of message and up to 3 of the app's buttons. It stays 6 s (paused while hovered); urgent ones stay until closed. Clicking the text runs its main action; × closes the card only.
      - **Alerts tab:** every notification, newest first, as fixed-height cards with a scrollbar. Click one to run its main action, × removes it, "Clear" removes all.
      - **Resting pill:** a bell with the unread count, cleared when the Alerts tab opens.
      - **Held back:** Focus and fullscreen windows hold the card back (urgent ones still show); they still land in Alerts. Notifications are not kept across a shell restart.
      - **Tested:** notify-send plain, with buttons (clicking Reply delivered the `reply` action), urgent, and the Alerts list.
      - **IPC:** `qs ipc -c neon-glass call shell clearNotifications`.
    - **Power saver (System tab, 2026-11-26):** `scripts/power-saver.sh` switches KDE's profile to power-saver and the built-in screen to 60 Hz at the same resolution. The shell also drops its blur (the glass turns solid, `Theme.lowPower`) and the equaliser. Turning it off restores the previous profile and refresh rate (kept in `~/.local/share/neon-glass/power-saver.{mode,profile}`). The on/off state persists in `.../power-saver`. IPC: `qs ipc -c neon-glass call shell powerSaver true|false`. Tested on and off.
    - **Quick settings in the System tab:** › on Wi-Fi or Bluetooth (or right-click) opens a page inside the island.
      - **Wi-Fi page:** nearby networks (nmcli), tap to join, a password bar for new secured networks (sent to `nmcli --ask` on stdin), tap the connected one to disconnect.
      - **Bluetooth page:** known and nearby devices; tap to connect, disconnect or pair (bluetoothctl).
      - Both pages have an on/off switch and a "More settings" link to KDE's dialog.
    - **IPC:** `qs ipc -c neon-glass call island tab <media|calendar|system|shelf>` and `... island page <wifi|bt>`.
    - The reserved top space is now 62px.
  - **Tray pill: removed 2026-11-26, now part of the island.** Battery and a Wi-Fi-off icon sit at rest; battery shows in the tab bar when open; tray apps (with menus) and Lock are in the System tab. Volume is on scroll and in Media.
  - **Now playing card (2026-12-04):** `shell/NowPlaying.qml`, bottom-right on the desktop opposite the clock, frosted like it. Shows on each screen that no window fills, while Spotify plays and for 1 min after a pause. Cover (click raises Spotify), title, artist, lyrics (sung line in the accent, centred, click a synced line to jump), seek bar, shuffle / prev / play / next / repeat. Lyrics from LRCLIB (`/api/get`, then `/api/search`; title, artist, album and length are sent), fetched only while the card shows, cached in `svc.lyrics` for all screens (in memory). Plain-only lyrics are paced evenly over the track. Checked in a screenshot on eDP-1 with synced lyrics.
  - **Desktop clock:** the large white pixel clock, bottom-left, on a frosted glass card (blurred like the island) so it reads on busy wallpapers. The date line is in the accent colour.
  - **Dock:** pinned apps as line icons, then any other app with open windows (its own icon, after a divider). The grid button opens KRunner for now.
    - **Window-aware (2026-11-26):** `kwin/covered.js` prints the window list (`neon-glass windows=[...]`), and the dock acts on windows through KWin's window runner on D-Bus (`/WindowsRunner` Run `"<action>_<id>"`: 0 activate, 1 close, 2 minimise).
    - **Click:** with no window it launches the app. Otherwise it brings the app's window up; clicking again cycles through its windows, and with a single window in front it minimises it.
    - **Hover (0.4 s):** shows that app's windows; click one to focus it, or × to close it.
    - **Right-click:** the same list plus New window and Close all.
    - **Running bar:** longer with 2 or more windows, brighter for the app in front.
    - **IPC:** `qs ipc -c neon-glass call dock list <index>` (after `call shell peekDock`). **Hover-only (2026-11-26):** hidden until the pointer touches the bottom edge right under it (a 3px strip the dock's width; elsewhere along the edge does nothing). It springs up 6px above the edge, over windows, and hides 0.7 s after leaving. No space is reserved at the bottom, so windows get the full height. `qs ipc -c neon-glass call shell peekDock` shows it for 3 s.
  - **Island visibility (2026-11-26, latest):** no space is reserved anywhere. The island shows only while its spot (top centre, about 380 x 58 px) is free. Any visible window there on the current desktop (maximised, or just dragged up) sends it away. While hidden, a 3px strip at the top edge, as wide as the island, reveals it. `kwin/covered.js` sends `neon-glass overlap=<screen names> by=<apps>` and `covered=… screen=<name>`; since 2026-12-04 each screen's island hides only for windows on that screen (before, one window hid the island on both). Hover reveal (`revealTop`) and the fullscreen alert filter are still shared across screens. **Script watchdog (2026-12-04):** the script once vanished from KWin while the shell ran (KWin did not restart; cause not found), leaving the island blind and always shown. Services now re-asks `loadScript` + `start` every 30 s; KWin ignores it (-1) while the script is loaded. Check with `qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded neon-glass-covered`. Checked: shown on an empty desktop, hidden over Konsole.
  - **Earlier auto-hide notes (2026-11-26):** only while a window is **fullscreen** do the pills, island and dock slide away and the reserved space get released. Maximised windows sit below the top pills and run to the bottom of the screen. A 2px strip at the top edge brings the top row back.
  - **Island by scenario:**
    - **Empty desktop, normal or maximised window:** the resting pill is visible and all alerts show.
    - **Fullscreen:** hidden. Only alerts you cause (volume, brightness, Caps Lock, Focus) and low battery drop in.
    - **Focus:** the same filter as fullscreen. The mic and recording dots stay at rest.
    - **Player is the fullscreen app** (a film in the browser): no music activity for it.
    - **Recording or sharing the screen:** a red dot at rest, detected from KWin's PipeWire video stream (not yet tested with a real recording).

## In progress

- Lock screen: built and tested in the greeter's test mode on 2026-11-26 (rest, typing, wrong password, Esc). **Waiting for you:** type your real password in the test greeter (`/usr/lib/x86_64-linux-gnu/libexec/kscreenlocker_greet --testing`, which doesn't lock anything) before relying on it. If a real lock ever gets stuck, switch to a TTY (Ctrl+Alt+F3), log in, and run `loginctl unlock-session`.
- Notifications: built and tested on 2026-11-26 (see Done). Still to try with real apps over a few days (Slack, Firefox, KDE apps) and with Focus on.

- Island Wi-Fi and Bluetooth pages: both lists render from real data (screenshot). Still to try by hand: joining a new secured network with a password, plus connecting and pairing devices.
- Island scenarios: maximised (stays visible) and fullscreen (hides; volume drops in, mic is held back) checked in screenshots.
- Island polish: built and checked in screenshots (all tabs, plus the volume, brightness and mic alerts). Still to try by hand: hover timing, the swipe direction, drag in and out of the shelf, Caps Lock, Bluetooth, the charger, and whether Plasma's own pop-up stays hidden when you press the volume and brightness keys.

- Auto-hide: waiting for the reveal test above.

## Next

**Performance and memory (measured 2026-11-27; the user wants this done):** the shell uses 278 MB of real memory, its helpers 77 MB (67 MB is `journalctl`), and plasmashell 455 MB, now only for the desktop wallpaper. Planned, biggest win first:
- a. Draw the wallpaper in Quickshell and stop plasmashell (about −400 MB; loses Plasma's desktop icons and desktop menu: the user decides).
- b. **Done 2026-11-27:** each island tab page is a Loader, built only while it is on screen (and while it fades out). All 7 tabs and the Wi-Fi page checked in screenshots. Measured saving is small and noisy (fresh start 221 vs 242 MB): most of the shell is Qt, the GPU driver and the blur, not the pages. The big remaining win is c (the journalctl bridge).
- c. **Done 2026-11-28:** the KWin script calls the shell over D-Bus (`callDBus` → `Bridge` in `plugin/bridge.h`, service `org.neonglass.Shell`) instead of printing to the journal for `journalctl -f`. The 67–72 MB `journalctl` process is gone, no more journal writes (105 lines per 20 min before), and events arrive without a process in between. `Bridge.call()` replaces `qdbus6` for the frequent calls (window focus/close/minimise, desktop switch, wallpaper pause, loading the script). The rare ones stay on `qdbus6`: night light (it takes a uint) and the launcher's log out, restart and shut down. Shell after a fresh start: 234 MB anonymous memory, the same as before.
- d. **Done 2026-11-28:** the island's surface hugs the pill once it has settled (840×394 only while it moves or is open); the dock's is a 3 px strip once it has slid away, and makes room for the window list only while that shows. KWin no longer blends large empty areas over a playing video wallpaper. Checked: rest, opening, open, hidden; dock reveal, window list, hide.
- e. **Done 2026-11-28:** the 13 catalog videos above 30 fps were re-encoded at 30 (half the decoding), and `neon-wallpaper` now caps new ones at 30.
- a. The user said "not now" (2026-11-28): plasmashell keeps drawing the wallpaper.
Suggested order: b and c first (safe, no features lost), then a once the user decides.


1. NVIDIA driver (later, your call): the 550 DKMS module was only built for kernel 6.12.74; you run 6.12.111 without its headers, so no NVIDIA driver loads (no GPU apps; the G14's HDMI port is wired to the NVIDIA GPU). Fix: `sudo apt install linux-headers-$(uname -r)`, then reboot. Runtime power management (`auto`) then lets it sleep and wake on demand.
2. Login screen: sddm/ is the lock screen's look for SDDM (sddm/install-sddm.sh, run with sudo; it copies the current lock wallpaper video, colours and fonts, since SDDM cannot read ~). Rerun it to refresh the wallpaper. Empty password + Enter = fingerprint.
3. Designs: all done 2026-11-28. Power menu: `shell/PowerMenu.qml`, Ctrl+Alt+Del or "Power menu" in the launcher; log out, restart and shut down need a second press. Alt+Tab: `switcher/`, a KWin window switcher layout linked into `~/.local/share/kwin/tabbox/neon-glass`; its accent is Plasma's accent colour. Window decorations: an Aurorae theme, `decoration/NeonGlass`, generated by `decoration/make.py` (dark 34 px bar, hairline outline, line-icon buttons; close hovers red). The corners stay square: Aurorae's corner pieces can't be wider than the 1 px border. `tools/vmouse.py` can hold Alt and press Tab for tests.

4. Ricing to-do (added 2026-12-02, none started):
   - Boot screens: GRUB still uses the Minecraft theme (minegrub), which clashes; no Plymouth splash. (SDDM: done, item 2.)
   - App themes: Kvantum (Qt) and a GTK theme, so Dolphin, Firefox and file dialogs match the glass look.
   - Icons and cursor: a matching icon pack (e.g. Papirus with accent-coloured folders) and a cursor theme.
   - Shell prompt: Starship in the neon colours, plus a Nerd Font for the terminal.
   - CLI tools: btop, bat, eza and lazygit themed to the accent.
   - Editor: VS Code or Neovim colour scheme generated from the same palette.
   - Apps: Firefox userChrome.css, Spotify (Spicetify), Discord (Vesktop themes).
   - Notifications and popups: notification popups drawn by the shell instead of Plasma's (the island already shows volume and brightness alerts; check whether Plasma's OSD still shows too).
   - Motion: window open/close animations and rounded window corners (KWin effects).
   - Sound: a small UI sound theme for login, notifications and the power menu.
   - Workflow: optional tiling (Krohnkite/Polonium) and keyboard shortcut layers.
   - Showcase: README screenshots or a short screen recording, like an r/unixporn post.

## Notes and gotchas

| Topic | Note |
|---|---|
| KWin 6.3 | No foreign-toplevel, ext-workspace or ext-background-effect for outside shells. Desktops come over D-Bus; window state comes from the KWin script `shell/kwin/covered.js`, which prints to the user journal. |
| Plasma panels | Plasma stacks panels that share an edge, so separate pills need the Quickshell shell. |
| Quickshell build | Needs `-DCRASH_HANDLER=OFF` and a private wayland-protocols 1.47, because Debian ships 1.44. |
| Stopping the shell | `qs kill -c neon-glass` stops one instance per call, so loop it. Don't `pkill -f` with a pattern that appears in the same command line, or it kills itself. |
| Pixelify Sans | The variable font gives wrong bold glyphs in Qt, so static weights are generated. Its 2 and 5 are boxy by design. |
| fastfetch | Image logos fail when the terminal can't report its pixel size, so logos are pre-rendered with chafa into `~/.cache/neon-glass/logos`. |
| Logos in git | The source photos stay out of git (`logos/originals/`), and so do the pixel PNGs, because the artwork isn't ours. |
| mawk | It buffers its input, so `dbus-monitor \| awk` prints nothing live. Use a shell `while read` loop (`scripts/brightness.sh`). |
| Restarting the shell | `qs kill` sometimes hangs. Use `kill $(pgrep -x qs)`; orphaned `dbus-monitor` children can stay behind, so find them with `pgrep -f "[d]bus-monitor ..."`. |
| Quickshell masks | `Region { item: cond ? a : b }` does not follow a switch to a different item. Use one item whose size changes. |
| Hover in Qt Quick | A HoverHandler on a sibling underneath loses the hover when the pointer is over another item's HoverHandler. Put it on an ancestor, and drive reveal/hide from one combined `anyHover` binding. |
| Testing the pointer | `tools/vmouse.py` makes a virtual mouse through /dev/uinput. Anchor moves in the bottom-left corner (top-left opens KWin's Overview). Moves are queued, so wait before checking. |
| NVIDIA GPU | It had no driver and `power/control=on`, so it never slept. Fixed 2026-11-26 with `/etc/udev/rules.d/80-nvidia-pm.rules` (NVIDIA VGA → `power/control=auto`); it now reads "suspended". On battery the draw went from 36–37 W to 10–12 W (the busy Firefox tab was also gone by then). This is machine setup, outside the theme. |
| Battery (2026-11-26) | The shell used to start about 14 processes a second (Caps Lock `cat` every 0.4 s, two `qdbus6` calls every 0.8 s for desktops, nmcli and bluetoothctl every 4–5 s, stats.sh always on), which kept the CPU awake. Now it starts **0** while idle. Desktops come from the KWin script; Wi-Fi and Bluetooth re-read on `gdbus monitor --system` events; Caps Lock is read in-process with FileView; stats.sh runs only while the System tab is open; cava only while the equaliser is on screen (20 fps, no per-frame animation); the clock ticks in seconds only on the Calendar tab. Keep new features event-driven: no polling with new processes. |
| Video wallpaper decoding | Qt's FFmpeg backend tries CUDA before VA-API; the NVIDIA userspace libs make CUDA look available without the kernel driver, so every video was decoded in software. `~/.config/environment.d/90-neon-glass-video.conf` sets `QT_FFMPEG_DECODING_HW_DEVICE_TYPES=vaapi` (AMD video engine) for Plasma and the lock screen. |
| Wallpaper Engine (2026-11-27/28) | The user owns Wallpaper Engine (Steam); no live engine, only videos. **Video items:** `neon-wallpaper --wallpaper-engine` imports every subscribed Workshop video not yet in the catalog (named by title). **Scenes:** `tools/scene-to-video.sh <title part or id>` (`--list` shows them) records each into a catalog video. The recorder is linux-wallpaperengine (GPL-3.0; no Debian package or prebuilt release, so it is compiled once, ~15 min, from the latest code plus `patches/linux-wallpaperengine.patch`, which adds `--record`) and kept in `~/.local/lib/neon-glass/wallpaperengine` (1.5 GB, used only while recording; the source is deleted after a check that no library still loads from it). Each scene is unpacked from `scene.pkg` with its mouse-driven effects (depth parallax) switched off: a video has no mouse, and in this renderer depth parallax shifted Luffy's hand down and smeared the top edge (three renderer fixes tried, none helped; the author's preview shows no smear in the real engine). Tried and removed on 11-27: running scenes live (40–87% Radeon while visible). |
| Black bars in videos | `neon-wallpaper` runs `cropdetect` on the first 4 s (after any rotation) and crops real bars (more than 2% gone, at least a quarter of each side kept) before filling the screen. Videos are written as `*.part.mp4` and renamed when complete, so the shuffle never picks a half-written one. |
| Jittery wallpapers | Some downloads repeat frames irregularly (20–24 fps animation stretched to 30 or 60), which stutters. Fixed for 6 clips (2026-11-27): `mpdecimate` at full size with video only, count the frames left, `setpts=N/(fps*TB)` to space them evenly over the same length, then `neon-wallpaper`. Repeats went from 12–46% to 0–2%, lengths unchanged. A first attempt counted audio packets as frames and played some clips too fast: always check length against the source. |
| Video wallpaper switching | QtMultimedia's Video only autoplays its first source; after a switch it sat stopped on the still frame ("stuck"). The plugin now calls play()/pause() whenever the URL or `Paused` changes, and a 3 s watchdog restarts playback if the position stops moving while it should play. Tested: three switches in a row all moving. A shell reload restarts the shuffle timer. |
| Blur flicker | KWin 6.3 only notices a blur change when the surface gets a NEW `org_kde_kwin_blur` object; changing the region of the current one is ignored. KWindowEffects makes a new one per call but releases the old one at once, which drops the blur for a frame (the jitter). The plugin now speaks the protocol itself (`plugin/protocols/blur.xml`): a new object per change, old ones released 250 ms later, unchanged shapes skipped. So the island and dock send their real shape every frame and the blur follows the animation. `NEONGLASS_BLUR_DEBUG=1` logs each update. Pages no longer scale while fading (pixel text shimmers), and the size spring is firmer (damping 0.6). |
| Blur timing | A shape sent before the window exists is dropped, so every blurred surface also re-sends it on `onBackingWindowVisibleChanged` (`applyBlur()`). |
| Restarting by hand | `QML_IMPORT_PATH=~/.local/lib/qml qs -c neon-glass -d`, or the shell fails to load `NeonGlass.Blur`. |
| Debugging | `qs ipc -c neon-glass call shell state`, `qs ipc -c neon-glass call island toggle`, `qs log -c neon-glass` |
