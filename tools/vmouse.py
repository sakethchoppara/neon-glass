#!/usr/bin/env python3
"""Virtual mouse for testing the shell. Reads commands from a FIFO, one per line:
     move X Y      put the pointer at logical X,Y (anchors in the bottom-left corner first; screen height 960)
     rel DX DY     relative move
     click left|right|middle
     scroll N      vertical wheel clicks (positive = up)
     type TEXT     type lowercase letters and digits (a keyboard is part of the device)
     key NAME      press one key: enter, esc, backspace, down, up, tab, alt
     hold NAME / release NAME   keep a key down (e.g. hold alt, key tab, release alt)
     quit
Needs write access to /dev/uinput. After it starts, make its acceleration flat so moves are exact:
     D=$(the /org/kde/KWin/InputDevice/eventN whose name is "neon-glass test mouse")
     qdbus6 org.kde.KWin $D org.freedesktop.DBus.Properties.Set org.kde.KWin.InputDevice pointerAccelerationProfileFlat true
Moves are queued: wait for them (about 0.3 s per move) before checking results."""
import fcntl, os, struct, sys, time

FIFO = sys.argv[1]
EV_SYN, EV_KEY, EV_REL = 0, 1, 2
REL_X, REL_Y, REL_WHEEL = 0, 1, 8
BTN = {"left": 0x110, "right": 0x111, "middle": 0x112}
KEYS = {"enter": 28, "esc": 1, "backspace": 14, " ": 57, "-": 12, "/": 53, ".": 52, "down": 108, "up": 103, "alt": 56, "tab": 15}
for i, ch in enumerate("1234567890"): KEYS[ch] = 2 + i
for row, start in (("qwertyuiop", 16), ("asdfghjkl", 30), ("zxcvbnm", 44)):
    for i, ch in enumerate(row): KEYS[ch] = start + i
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_RELBIT = 0x40045564, 0x40045565, 0x40045566
UI_DEV_CREATE, UI_DEV_DESTROY = 0x5501, 0x5502

fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
for ev in (EV_KEY, EV_REL):
    fcntl.ioctl(fd, UI_SET_EVBIT, ev)
for b in list(BTN.values()) + list(KEYS.values()):
    fcntl.ioctl(fd, UI_SET_KEYBIT, b)
for r in (REL_X, REL_Y, REL_WHEEL):
    fcntl.ioctl(fd, UI_SET_RELBIT, r)
name = b"neon-glass test mouse".ljust(80, b"\0")
os.write(fd, name + struct.pack("HHHHi", 0x03, 0x1234, 0x5678, 1, 0) + b"\0" * (64 * 4 * 4))
fcntl.ioctl(fd, UI_DEV_CREATE)

def emit(t, c, v):
    os.write(fd, struct.pack("llHHi", 0, 0, t, c, v))

def syn():
    emit(EV_SYN, 0, 0)

def rel(dx, dy):
    # small steps, so libinput never sees one huge jump
    while dx or dy:
        sx = max(-40, min(40, dx)); sy = max(-40, min(40, dy))
        emit(EV_REL, REL_X, sx); emit(EV_REL, REL_Y, sy); syn()
        dx -= sx; dy -= sy
        time.sleep(0.002)

if not os.path.exists(FIFO):
    os.mkfifo(FIFO)
print("ready", flush=True)
while True:
    with open(FIFO) as f:
        for line in f:
            p = line.split()
            if not p:
                continue
            if p[0] == "quit":
                fcntl.ioctl(fd, UI_DEV_DESTROY); sys.exit(0)
            if p[0] == "move":
                # anchor in the bottom-left corner (the top-left one opens KWin's Overview), then move up/right
                rel(-3000, 0); rel(0, 3000); time.sleep(0.05); rel(int(p[1]), int(p[2]) - int(p[3] if len(p) > 3 else 959))
            elif p[0] == "rel":
                rel(int(p[1]), int(p[2]))
            elif p[0] == "click":
                b = BTN[p[1]]
                emit(EV_KEY, b, 1); syn(); time.sleep(0.05); emit(EV_KEY, b, 0); syn()
            elif p[0] in ("type", "key"):
                for k in ([KEYS[c] for c in " ".join(p[1:])] if p[0] == "type" else [KEYS[p[1]]]):
                    emit(EV_KEY, k, 1); syn(); time.sleep(0.02); emit(EV_KEY, k, 0); syn(); time.sleep(0.03)
            elif p[0] in ("hold", "release"):
                emit(EV_KEY, KEYS[p[1]], 1 if p[0] == "hold" else 0); syn()
            elif p[0] == "scroll":
                emit(EV_REL, REL_WHEEL, int(p[1])); syn()
