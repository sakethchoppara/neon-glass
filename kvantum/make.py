#!/usr/bin/env python3
"""Writes the Neon Glass Kvantum theme (the look of Qt apps: Dolphin, System Settings, Kate...):
dark glass windows that KWin blurs, hairline outlines, rounded controls, and the wallpaper's accent on
selections, focus, sliders, checkboxes and progress. Elements not drawn here fall back to Kvantum's default.
    make.py [ACCENT] [OUTDIR]     accent like "#c8ff2e" (default), OUTDIR default ~/.config/Kvantum/NeonGlass
neon-theme reruns it when the accent changes; apps pick it up when they next start."""
import os, sys

ACCENT = sys.argv[1] if len(sys.argv) > 1 else "#c8ff2e"
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.expanduser("~/.config/Kvantum/NeonGlass")

WINDOW = "#121212"          # the shell's glass
WINDOW_A = 0.86             # window opacity (KWin blurs behind it)
BASE = "#0e0e0e"            # views and text fields
INK, INK2, DIM = "#f5f5f5", "#9b9b9b", "#5c5c5c"

def a(color, alpha):
    """colour + opacity as SVG attributes' value pair"""
    return (color, alpha)

WHITE = "#ffffff"
TILE = a(WHITE, 0.05); TILE_HOVER = a(WHITE, 0.09); LINE = a(WHITE, 0.10); LINE_HOVER = a(WHITE, 0.18)
ACC_FILL = a(ACCENT, 0.18); ACC_FILL_STRONG = a(ACCENT, 0.28); ACC_LINE = a(ACCENT, 0.65)
NONE = None

parts = []      # SVG snippets
cursor = [0]    # next free y in the sheet, so pieces never overlap

def paint(c, kind="fill"):
    if c is None: return f'{kind}="none"'
    return f'{kind}="{c[0]}" {kind}-opacity="{c[1]}"'

def piece(id_, w, h, body):
    """one element: an invisible box fixes its bounds, then the drawing"""
    y = cursor[0]; cursor[0] += h + 4
    parts.append(f'<g id="{id_}" transform="translate(0,{y})"><rect width="{w}" height="{h}" fill="#000" opacity="0"/>{body}</g>')

def frame(name, f, r, fill, line, interior=True):
    """a rounded box as Kvantum's nine pieces (name-top, name-topleft, ...) plus the interior (name).
    f = frame width in px, r = corner radius (<= f), line = 1 px outline or None"""
    S = 8                                    # stretched pieces' nominal size
    fp, lp = paint(fill), paint(line, "stroke")
    def corner(rot):
        # top-left corner, rotated into place: fill the quarter, stroke the arc
        body = (f'<path d="M0,{f} L0,{r} A{r},{r} 0 0 1 {r},0 L{f},0 L{f},{f} Z" {fp}/>'
                + (f'<path d="M0.5,{f} L0.5,{r} A{r-0.5},{r-0.5} 0 0 1 {r},0.5 L{f},0.5" fill="none" {lp} stroke-width="1"/>' if line else ""))
        return f'<g transform="rotate({rot},{f/2},{f/2})">{body}</g>'
    piece(f"{name}-topleft", f, f, corner(0))
    piece(f"{name}-topright", f, f, corner(90))
    piece(f"{name}-bottomright", f, f, corner(180))
    piece(f"{name}-bottomleft", f, f, corner(270))
    edge_line = lambda x1, y1, x2, y2: f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" {lp} stroke-width="1"/>' if line else ""
    piece(f"{name}-top", S, f, f'<rect width="{S}" height="{f}" {fp}/>' + edge_line(0, 0.5, S, 0.5))
    piece(f"{name}-bottom", S, f, f'<rect width="{S}" height="{f}" {fp}/>' + edge_line(0, f - 0.5, S, f - 0.5))
    piece(f"{name}-left", f, S, f'<rect width="{f}" height="{S}" {fp}/>' + edge_line(0.5, 0, 0.5, S))
    piece(f"{name}-right", f, S, f'<rect width="{f}" height="{S}" {fp}/>' + edge_line(f - 0.5, 0, f - 0.5, S))
    if interior:
        piece(name, S, S, f'<rect width="{S}" height="{S}" {fp}/>')

def states(el, f, r, table, interior=True):
    for st, (fill, line) in table.items():
        frame(f"{el}-{st}", f, r, fill, line, interior)

# ---------- buttons, tool buttons, combo boxes, tabs ----------
states("button", 6, 6, {
    "normal": (TILE, LINE), "focused": (TILE_HOVER, LINE_HOVER), "pressed": (ACC_FILL_STRONG, ACC_LINE),
    "toggled": (ACC_FILL, ACC_LINE), "disabled": (a(WHITE, 0.03), a(WHITE, 0.05)),
})
states("tbutton", 6, 6, {        # flat tool buttons: nothing until hovered
    "normal": (NONE, NONE), "focused": (TILE_HOVER, NONE), "pressed": (ACC_FILL_STRONG, NONE),
    "toggled": (ACC_FILL, NONE), "disabled": (NONE, NONE),
})
states("tab", 6, 6, {
    "normal": (NONE, NONE), "focused": (TILE, NONE), "toggled": (TILE_HOVER, LINE), "pressed": (TILE_HOVER, LINE),
    "disabled": (NONE, NONE),
})
# ---------- text fields, views, frames ----------
states("lineedit", 6, 6, {
    "normal": (a(BASE, 1), LINE), "focused": (a(BASE, 1), ACC_LINE), "disabled": (a(BASE, 0.5), a(WHITE, 0.05)),
})
states("common", 6, 6, {"normal": (NONE, LINE)}, interior=False)
states("tframe", 8, 8, {"normal": (NONE, LINE)}, interior=False)
states("group", 8, 8, {"normal": (a(WHITE, 0.02), LINE)})
states("itemview", 4, 4, {
    "normal": (NONE, NONE), "focused": (TILE_HOVER, NONE), "pressed": (ACC_FILL_STRONG, NONE), "toggled": (ACC_FILL, NONE),
})
# ---------- menus and tooltips ----------
states("menu", 8, 8, {"normal": (a(WINDOW, 0.94), LINE)})
states("tooltip", 6, 6, {"normal": (a(WINDOW, 0.96), LINE)})
states("menuitem", 4, 4, {"normal": (NONE, NONE), "focused": (ACC_FILL, NONE), "pressed": (ACC_FILL_STRONG, NONE), "toggled": (ACC_FILL, NONE)})
states("menubaritem", 4, 4, {"normal": (NONE, NONE), "focused": (TILE_HOVER, NONE), "pressed": (ACC_FILL, NONE), "toggled": (ACC_FILL, NONE)})
# ---------- scroll bars, sliders, progress ----------
states("scrollbarslider", 4, 4, {
    "normal": (a(WHITE, 0.22), NONE), "focused": (a(WHITE, 0.38), NONE), "pressed": (a(ACCENT, 0.9), NONE), "disabled": (a(WHITE, 0.08), NONE),
})
states("slider", 3, 3, {"normal": (a(WHITE, 0.14), NONE), "toggled": (a(ACCENT, 1), NONE), "disabled": (a(WHITE, 0.06), NONE)})
states("progress", 4, 4, {"normal": (a(WHITE, 0.10), NONE)})
states("progress-pattern", 4, 4, {"normal": (a(ACCENT, 1), NONE), "disabled": (a(WHITE, 0.2), NONE)})

# ---------- windows: plain fills (the window's own interior) ----------
for el in ("window-normal", "dialog-normal"):
    piece(el, 8, 8, f'<rect width="8" height="8" fill="{WINDOW}" fill-opacity="{WINDOW_A}"/>')

# ---------- small indicators ----------
def knob(id_, fill, line=None, size=18):
    c = size / 2
    piece(id_, size, size, f'<circle cx="{c}" cy="{c}" r="{c - 1}" {paint(fill)} {paint(line, "stroke")} stroke-width="1"/>')
for st, fill in (("normal", a(ACCENT, 1)), ("focused", a(ACCENT, 1)), ("pressed", a(ACCENT, 1)), ("disabled", a(WHITE, 0.3))):
    knob(f"slidercursor-{st}", fill, a("#000000", 0.35))

CHECK = '<path d="M4.5,8.5 L7,11 L11.5,5.5" fill="none" stroke="{c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>'
DASH = '<line x1="5" y1="8" x2="11" y2="8" stroke="{c}" stroke-width="1.8" stroke-linecap="round"/>'
def box(id_, fill, line, mark=""):
    piece(id_, 16, 16, f'<rect x="0.5" y="0.5" width="15" height="15" rx="4.5" {paint(fill)} {paint(line, "stroke")} stroke-width="1"/>' + mark)
def dot(id_, fill, line, mark=False):
    piece(id_, 16, 16, f'<circle cx="8" cy="8" r="7.5" {paint(fill)} {paint(line, "stroke")} stroke-width="1"/>'
                       + (f'<circle cx="8" cy="8" r="3" fill="#0a0a0a"/>' if mark else ""))
off = {"normal": (TILE, LINE_HOVER), "focused": (TILE_HOVER, ACC_LINE), "pressed": (ACC_FILL, ACC_LINE), "disabled": (a(WHITE, 0.03), a(WHITE, 0.08))}
for st, (fill, line) in off.items():
    box(f"checkbox-{st}", fill, line); dot(f"radio-{st}", fill, line)
    on_fill = a(ACCENT, 1) if st != "disabled" else a(WHITE, 0.2)
    box(f"checkbox-checked-{st}", on_fill, NONE, CHECK.format(c="#0a0a0a"))
    box(f"checkbox-tristate-{st}", on_fill, NONE, DASH.format(c="#0a0a0a"))
    dot(f"radio-checked-{st}", on_fill, NONE, True)

# arrows: line chevrons
CHEV = {"down": "M3,4.5 L6,7.5 L9,4.5", "up": "M3,7.5 L6,4.5 L9,7.5", "left": "M7.5,3 L4.5,6 L7.5,9", "right": "M4.5,3 L7.5,6 L4.5,9"}
for d, path in CHEV.items():
    for st, col in (("normal", INK2), ("focused", INK), ("pressed", ACCENT), ("toggled", INK), ("disabled", DIM)):
        piece(f"arrow-{d}-{st}", 12, 12, f'<path d="{path}" fill="none" stroke="{col}" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/>')

sheet_h = cursor[0]
svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="64" height="{sheet_h}" viewBox="0 0 64 {sheet_h}">'
       + "".join(parts) + "</svg>\n")

def text(normal=INK, focus=INK, press=INK, toggle=INK):
    return f"text.normal.color={normal}\ntext.focus.color={focus}\ntext.press.color={press}\ntext.toggle.color={toggle}\n"

kvconfig = f"""[%General]
author=Neon Glass
comment=Dark glass with the wallpaper's accent (generated by kvantum/make.py)
composite=true
translucent_windows=true
blurring=true
popup_blurring=true
reduce_window_opacity=0
reduce_menu_opacity=0
menu_shadow_depth=8
tooltip_shadow_depth=6
menu_blur_radius=0
tooltip_blur_radius=0
spread_menuitems=true
transient_scrollbar=true
scroll_width=10
scroll_min_extent=40
scroll_arrows=false
slider_width=6
slider_handle_width=18
slider_handle_length=18
check_size=16
progressbar_thickness=6
textless_progressbar=false
animate_states=true
no_window_pattern=true
dark_titlebar=true
respect_DE=true
group_toolbar_buttons=false
toolbutton_style=0
combo_as_lineedit=true
combo_menu=true
inline_spin_indicators=true
vertical_spin_indicators=false
remove_extra_frames=true
layout_spacing=4
submenu_overlap=0
tooltip_delay=-1
x11drag=menubar_and_primary_toolbar
alt_mnemonic=true
fill_rubberband=false
small_icon_size=16
large_icon_size=32
button_icon_size=16
toolbar_icon_size=22
opaque=kaffeine,kmplayer,subtitlecomposer,kdenlive,vlc,smplayer,smplayer2,mpv,haruna,avidemux,kamoso,QtCreator,VirtualBox,VirtualBoxVM,dragon,digikam,obs,krita,okular,gwenview

[GeneralColors]
window.color={WINDOW}
base.color={BASE}
alt.base.color=#141414
button.color=#1c1c1c
light.color=#2a2a2a
mid.light.color=#222222
dark.color=#0a0a0a
mid.color=#181818
shadow.color=#000000
highlight.color={ACCENT}
inactive.highlight.color=#3a3a3a
text.color={INK}
window.text.color={INK}
button.text.color={INK}
disabled.text.color={DIM}
tooltip.text.color={INK}
highlight.text.color=#0a0a0a
link.color={ACCENT}
link.visited.color={ACCENT}
progress.indicator.text.color={INK}

[Hacks]
transparent_dolphin_view=false
transparent_ktitle_label=true
blur_translucent=true
respect_darkness=true
no_selection_tint=true
tint_on_mouseover=0
transparent_arrow_button=true
iconless_pushbutton=false
centered_forms=false
single_top_toolbar=true
disabled_icon_opacity=60

[PanelButtonCommand]
frame=true
frame.element=button
frame.top=6
frame.bottom=6
frame.left=6
frame.right=6
interior=true
interior.element=button
indicator.size=12
indicator.element=arrow
{text()}text.bold=false
min_height=+0.3font

[PanelButtonTool]
inherits=PanelButtonCommand
frame.element=tbutton
interior.element=tbutton

[ToolbarButton]
inherits=PanelButtonTool

[DropDownButton]
inherits=PanelButtonCommand
indicator.element=arrow

[ComboBox]
inherits=PanelButtonCommand

[IndicatorSpinBox]
inherits=PanelButtonCommand
frame=false
interior=false
indicator.element=arrow

[LineEdit]
inherits=PanelButtonCommand
frame.element=lineedit
interior.element=lineedit

[RadioButton]
inherits=PanelButtonCommand
frame=false
interior.element=radio
{text()}
[CheckBox]
inherits=PanelButtonCommand
frame=false
interior.element=checkbox
{text()}
[GenericFrame]
inherits=PanelButtonCommand
frame=true
interior=false
frame.element=common
frame.top=6
frame.bottom=6
frame.left=6
frame.right=6

[TabFrame]
inherits=GenericFrame
frame.element=tframe
frame.top=8
frame.bottom=8
frame.left=8
frame.right=8

[GroupBox]
inherits=GenericFrame
frame.element=group
interior=true
interior.element=group
frame.top=8
frame.bottom=8
frame.left=8
frame.right=8

[Tab]
inherits=PanelButtonCommand
frame.element=tab
interior.element=tab
{text(INK2, INK, INK, INK)}min_width=4font
min_height=+0.4font

[TabBarFrame]
inherits=GenericFrame
frame=false
interior=false

[ToolboxTab]
inherits=PanelButtonCommand

[HeaderSection]
inherits=PanelButtonCommand
frame.element=tbutton
interior.element=tbutton
{text(INK2, INK, INK, INK)}
[ItemView]
inherits=PanelButtonCommand
frame.element=itemview
interior.element=itemview
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4
{text(INK, INK, INK, INK)}
[TreeExpander]
inherits=PanelButtonCommand
frame=false
interior=false
indicator.element=arrow
indicator.size=12

[IndicatorArrow]
indicator.element=arrow
indicator.size=12

[Menu]
inherits=PanelButtonCommand
frame.element=menu
interior.element=menu
frame.top=8
frame.bottom=8
frame.left=8
frame.right=8
{text()}
[MenuItem]
inherits=PanelButtonCommand
frame.element=menuitem
interior.element=menuitem
indicator.element=arrow
frame.top=4
frame.bottom=4
frame.left=8
frame.right=8
{text()}min_height=+0.6font

[MenuBar]
inherits=PanelButtonCommand
frame=false
interior=false

[MenuBarItem]
inherits=PanelButtonCommand
frame.element=menubaritem
interior.element=menubaritem
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4

[ToolTip]
inherits=GenericFrame
frame.element=tooltip
interior=true
interior.element=tooltip
frame.top=6
frame.bottom=6
frame.left=8
frame.right=8
{text()}
[Toolbar]
inherits=PanelButtonCommand
frame=false
interior=false

[StatusBar]
inherits=GenericFrame
frame=false
interior=false

[Scrollbar]
inherits=PanelButtonCommand
indicator.element=arrow
indicator.size=0

[ScrollbarGroove]
inherits=PanelButtonCommand
frame=false
interior=false

[ScrollbarSlider]
inherits=PanelButtonCommand
frame.element=scrollbarslider
interior=true
interior.element=scrollbarslider
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4

[Slider]
inherits=PanelButtonCommand
frame.element=slider
interior.element=slider
frame.top=3
frame.bottom=3
frame.left=3
frame.right=3

[SliderCursor]
inherits=PanelButtonCommand
frame=false
interior.element=slidercursor

[Progressbar]
inherits=PanelButtonCommand
frame.element=progress
interior.element=progress
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4

[ProgressbarContents]
inherits=PanelButtonCommand
frame.element=progress-pattern
interior.element=progress-pattern
frame.top=4
frame.bottom=4
frame.left=4
frame.right=4
{text("#0a0a0a", "#0a0a0a", "#0a0a0a", "#0a0a0a")}
[Splitter]
indicator.size=0

[Dock]
inherits=PanelButtonCommand
frame=false
interior=false

[DockTitle]
inherits=PanelButtonCommand
frame=false
interior=false

[WindowTranslucent]
interior=true
interior.element=window

[DialogTranslucent]
interior=true
interior.element=dialog
"""

os.makedirs(OUT, exist_ok=True)
open(os.path.join(OUT, "NeonGlass.svg"), "w").write(svg)
open(os.path.join(OUT, "NeonGlass.kvconfig"), "w").write(kvconfig)
print(f"Kvantum theme NeonGlass ({ACCENT}) -> {OUT}")
