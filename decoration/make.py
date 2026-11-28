#!/usr/bin/env python3
"""Writes the Neon Glass Aurorae window decoration (NeonGlass/): a dark glass title bar, a hairline outline and
line-icon buttons (soft pill on hover, red for close). Rerun after changing the numbers or colours below."""
import os
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "NeonGlass")
TITLE = 34                       # title bar height
BAR, BAR_OFF = "#121212", "#0c0c0c"
LINE, LINE_OFF = "#2a2a2a", "#1c1c1c"   # outline: white at ~10% / 6% on the dark bar
INK, INK_OFF = "#f0f0f0", "#6e6e6e"
BW, BH = 30, 24                  # button
DANGER = "#ff5a5a"

def frame(prefix, bar, line):
    # nine-patch: the edges' sizes are the margins (left/right/bottom 1 px, top = the title bar)
    t, b = TITLE, 1
    parts = {
        "topleft": (0, 0, 1, t, f'<rect width="1" height="{t}" fill="{line}"/>'),
        "top": (10, 0, 10, t, f'<rect width="10" height="{t}" fill="{bar}"/><rect width="10" height="1" fill="{line}"/>'),
        "topright": (30, 0, 1, t, f'<rect width="1" height="{t}" fill="{line}"/>'),
        "left": (0, 50, 1, 10, f'<rect width="1" height="10" fill="{line}"/>'),
        "center": (10, 50, 10, 10, f'<rect width="10" height="10" fill="{bar}"/>'),   # all a maximised window gets
        "right": (30, 50, 1, 10, f'<rect width="1" height="10" fill="{line}"/>'),
        "bottomleft": (0, 70, 1, b, f'<rect width="1" height="{b}" fill="{line}"/>'),
        "bottom": (10, 70, 10, b, f'<rect width="10" height="{b}" fill="{line}"/>'),
        "bottomright": (30, 70, 1, b, f'<rect width="1" height="{b}" fill="{line}"/>'),
    }
    return "".join(f'<g id="{prefix}-{k}" transform="translate({x},{y})">{body}</g>' for k, (x, y, w, h, body) in parts.items())

def svg(body, w, h):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{body}</svg>\n'

def deco():
    body = frame("decoration", BAR, LINE) + frame("decoration-inactive", BAR_OFF, LINE_OFF)
    # maximised: no outline, just the bar
    body += frame("decoration-maximized", BAR, BAR) + frame("decoration-maximized-inactive", BAR_OFF, BAR_OFF)
    return svg(body, 40, 80)

ICONS = {  # 24x24 line icons, drawn at 12 px in the middle of the button
    "close": '<path d="M6 6l12 12M18 6L6 18"/>',
    "minimize": '<path d="M5 12h14"/>',
    "maximize": '<rect x="5" y="5" width="14" height="14" rx="3"/>',
    "restore": '<rect x="4" y="8" width="12" height="12" rx="2.5"/><path d="M8 8V6.5A2.5 2.5 0 0 1 10.5 4H17.5A2.5 2.5 0 0 1 20 6.5V13.5A2.5 2.5 0 0 1 17.5 16H16"/>',
}

def button(name):
    s = 12 / 24
    ox, oy = (BW - 12) / 2, (BH - 12) / 2
    def state(sid, ink, pill=None):
        bg = f'<rect width="{BW}" height="{BH}" rx="8" fill="{pill[0]}" fill-opacity="{pill[1]}"/>' if pill else \
             f'<rect width="{BW}" height="{BH}" fill="#000" fill-opacity="0"/>'
        icon = (f'<g transform="translate({ox},{oy}) scale({s})" fill="none" stroke="{ink}" stroke-width="2.6" '
                f'stroke-linecap="round" stroke-linejoin="round">{ICONS[name]}</g>')
        return f'<g id="{sid}">{bg}{icon}</g>'
    hot = (DANGER, 1) if name == "close" else ("#ffffff", 0.12)
    down = (DANGER, 0.8) if name == "close" else ("#ffffff", 0.2)
    body = (state("active-center", INK) + state("inactive-center", INK_OFF) + state("hover-center", "#ffffff", hot)
            + state("pressed-center", "#ffffff", down) + state("deactivated-center", INK_OFF))
    return svg(body, BW, BH)

os.makedirs(D, exist_ok=True)
open(os.path.join(D, "decoration.svg"), "w").write(deco())
for n in ICONS:
    open(os.path.join(D, n + ".svg"), "w").write(button(n))
open(os.path.join(D, "NeonGlassrc"), "w").write(f"""[General]
ActiveTextColor={int(INK[1:3],16)},{int(INK[3:5],16)},{int(INK[5:7],16)}
InactiveTextColor={int(INK_OFF[1:3],16)},{int(INK_OFF[3:5],16)},{int(INK_OFF[5:7],16)}
TitleAlignment=Center
TitleVerticalAlignment=Center
Animation=120
Shadow=true

[Layout]
BorderLeft=1
BorderRight=1
BorderBottom=1
TitleEdgeTop=1
TitleEdgeBottom=0
TitleEdgeLeft=8
TitleEdgeRight=6
TitleEdgeTopMaximized=0
TitleEdgeBottomMaximized=0
TitleEdgeLeftMaximized=8
TitleEdgeRightMaximized=6
TitleBorderLeft=8
TitleBorderRight=8
TitleHeight={TITLE - 1}
ButtonWidth={BW}
ButtonHeight={BH}
ButtonSpacing=4
ButtonMarginTop={(TITLE - 1 - BH) // 2}
ButtonMarginTopMaximized={(TITLE - BH) // 2}
ExplicitButtonSpacer=8
PaddingTop=0
PaddingBottom=0
PaddingLeft=0
PaddingRight=0
""")
open(os.path.join(D, "metadata.desktop"), "w").write("""[Desktop Entry]
Name=Neon Glass
Comment=Dark glass title bar with line-icon buttons
X-KDE-PluginInfo-Name=NeonGlass
X-KDE-PluginInfo-Category=
X-KDE-PluginInfo-License=GPL
""")
print("wrote", D)
