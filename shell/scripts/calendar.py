#!/usr/bin/env python3
"""Turn the synced .ics files into the island's event list: 60 days back to 180 days ahead (so any date picked
in the island's month grid has its events), repeating events expanded, cancelled and excluded instances
dropped, times converted to local time. Writes events.json next to the calendar folder, sorted:
[{ "title", "start", "end" (ms), "allDay", "cal", "location", "description", "links": [{text, url}],
   "attachments": [{name, url}], "organizer", "attendees": [names] }]"""
import glob, html, json, os, re, sys
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo
from dateutil.rrule import rrulestr

root = sys.argv[1]
LOCAL = datetime.now().astimezone().tzinfo
today = datetime.now(LOCAL).replace(hour=0, minute=0, second=0, microsecond=0)
window_start = today - timedelta(days=60)
window_end = today + timedelta(days=181)
URL = re.compile(r"https?://[^\s<>\"')\]]+")


def unescape(v):
    return v.replace("\\n", "\n").replace("\\N", "\n").replace("\\,", ",").replace("\\;", ";").replace("\\\\", "\\")


def plain(text):
    """Google sends HTML descriptions: keep the words and line breaks, drop the tags."""
    text = re.sub(r"(?i)<br\s*/?>|</p>|</div>|</li>", "\n", text)
    text = re.sub(r"(?i)<a [^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>", lambda m: m.group(2) if m.group(1) in m.group(2) else f"{m.group(2)} ({m.group(1)})", text)
    text = html.unescape(re.sub(r"<[^>]+>", "", text))
    # Google's boilerplate lines (the "created from an email" link stays: it opens the source email)
    noise = ("Learn more about Meet", "use the official Google Calendar app", "Please do not edit this section",
             "Reply for ", "Invitation from Google Calendar", "Forwarding this invitation")
    text = "\n".join(l for l in text.split("\n") if not any(n in l for n in noise))
    return re.sub(r"\n{3,}", "\n\n", text).strip()


NOISE_LINKS = ("g.co/calendar", "support.google.com", "accounts.google.com", "calendar.google.com/calendar/event")


def link_name(url):
    u = url.lower()
    if "mail.google.com" in u:
        return "Open the email"
    for key, name in (("meet.google", "Join Google Meet"), ("zoom.us", "Join Zoom"), ("teams.microsoft", "Join Teams"),
                      ("webex", "Join Webex"), ("docs.google", "Google Doc"), ("drive.google", "Google Drive"),
                      ("github.com", "GitHub"), ("figma.com", "Figma"), ("notion.", "Notion")):
        if key in u:
            return name
    return re.sub(r"^https?://(www\.)?", "", url).split("/")[0]


def lines(text):
    out = []
    for raw in text.replace("\r\n", "\n").split("\n"):   # unfold continuation lines
        if raw[:1] in (" ", "\t") and out:
            out[-1] += raw[1:]
        elif raw:
            out.append(raw)
    return out


def parse_dt(params, value):
    """(datetime in local time, all-day?)"""
    if params.get("VALUE") == "DATE" or (len(value) == 8 and value.isdigit()):
        d = datetime.strptime(value[:8], "%Y%m%d")
        return d.replace(tzinfo=LOCAL), True
    dt = datetime.strptime(value.rstrip("Z")[:15], "%Y%m%dT%H%M%S")
    if value.endswith("Z"):
        dt = dt.replace(tzinfo=timezone.utc)
    elif "TZID" in params:
        try:
            dt = dt.replace(tzinfo=ZoneInfo(params["TZID"]))
        except Exception:
            dt = dt.replace(tzinfo=LOCAL)
    else:
        dt = dt.replace(tzinfo=LOCAL)
    return dt.astimezone(LOCAL), False


def events_in(text):
    ev, cur = [], None
    multi = ("ATTACH", "ATTENDEE")
    for ln in lines(text):
        if ln == "BEGIN:VEVENT":
            cur = {"exdates": [], "ATTACH": [], "ATTENDEE": []}
        elif ln == "END:VEVENT" and cur is not None:
            ev.append(cur); cur = None
        elif cur is not None and ":" in ln:
            head, value = ln.split(":", 1)
            name, *ps = head.split(";")
            params = dict(p.split("=", 1) for p in ps if "=" in p)
            if name in ("DTSTART", "DTEND", "RECURRENCE-ID"):
                cur[name] = parse_dt(params, value)
            elif name == "EXDATE":
                cur["exdates"] += [parse_dt(params, v)[0] for v in value.split(",")]
            elif name in ("SUMMARY", "RRULE", "UID", "STATUS", "DURATION", "LOCATION", "DESCRIPTION", "URL", "X-GOOGLE-CONFERENCE"):
                cur[name] = unescape(value)
            elif name == "ORGANIZER":
                cur[name] = params.get("CN", value.split(":")[-1]).strip('"')
            elif name in multi:
                cur[name].append((params, value))
    return ev


def duration(e):
    if "DTEND" in e:
        return e["DTEND"][0] - e["DTSTART"][0]
    return timedelta(days=1) if e["DTSTART"][1] else timedelta(hours=1)


out, seen = [], set()
files = glob.glob(os.path.join(root, "links", "*.ics")) + glob.glob(os.path.join(root, "*", "*.ics"))
for path in files:
    cal = os.path.basename(os.path.dirname(path)) if "/links/" not in path else os.path.basename(path)[:-4]
    dn = os.path.join(os.path.dirname(path), "displayname")
    if os.path.exists(dn):
        with open(dn) as f:
            cal = f.read().strip()
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        continue
    named = re.search(r"^X-WR-CALNAME:(.+)$", text, re.M)      # a downloaded calendar's own name
    if named and "/links/" in path:
        cal = named.group(1).strip()
    evs = events_in(text)
    overrides = {(e.get("UID"), e["RECURRENCE-ID"][0]): e for e in evs if "RECURRENCE-ID" in e and "DTSTART" in e}
    for e in evs:
        if "DTSTART" not in e or "RECURRENCE-ID" in e:
            continue
        start, allday = e["DTSTART"]
        dur = duration(e)
        starts = [start]
        if "RRULE" in e:
            try:
                rule = rrulestr(e["RRULE"], dtstart=start)
                starts = rule.between(window_start - dur, window_end, inc=True)
            except Exception:
                starts = [start]
        for s in starts:
            if s in e["exdates"]:
                continue
            inst = overrides.get((e.get("UID"), s), e)
            if inst.get("STATUS") == "CANCELLED":
                continue
            st = inst["DTSTART"][0] if inst is not e else s
            en = st + (duration(inst) if inst is not e else dur)
            if en <= window_start or st >= window_end:
                continue
            key = (inst.get("SUMMARY"), st)
            if key in seen:
                continue
            seen.add(key)
            desc = plain(inst.get("DESCRIPTION", ""))
            links, seen_urls = [], set()
            for u in [inst.get("X-GOOGLE-CONFERENCE"), inst.get("URL")] + URL.findall(desc) + URL.findall(inst.get("LOCATION", "")):
                if u and u not in seen_urls and u.startswith("http") and not any(n in u for n in NOISE_LINKS):
                    seen_urls.add(u); links.append({"text": link_name(u), "url": u})
            attachments = [{"name": p.get("FILENAME") or p.get("X-FILENAME") or link_name(v), "url": v}
                           for p, v in inst.get("ATTACH", []) if v.startswith("http")]
            attendees = [p.get("CN", v.split(":")[-1]).strip('"') for p, v in inst.get("ATTENDEE", [])]
            out.append({"title": inst.get("SUMMARY") or "(no title)", "start": int(st.timestamp() * 1000),
                        "end": int(en.timestamp() * 1000), "allDay": allday, "cal": cal,
                        "location": inst.get("LOCATION", ""), "description": desc, "links": links[:6],
                        "attachments": attachments, "organizer": inst.get("ORGANIZER", ""), "attendees": attendees[:20]})

out.sort(key=lambda x: (x["start"], not x["allDay"]))
dest = os.path.join(os.path.dirname(root.rstrip("/")), "events.json")
tmp = dest + ".tmp"
with open(tmp, "w") as f:
    json.dump(out, f)
os.replace(tmp, dest)
print(f"{len(out)} events between {window_start:%d %b} and {window_end:%d %b %Y}")
