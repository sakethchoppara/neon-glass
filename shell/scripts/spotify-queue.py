#!/usr/bin/env python3
"""Spotify's play queue for the NowPlaying card. The desktop app's MPRIS has no queue (HasTrackList is false),
so this asks the Web API (GET /v1/me/player/queue, still open to Development Mode apps after February 2026).

    spotify-queue.py login <CLIENT_ID>   once: opens the browser to sign in, keeps a refresh token
    spotify-queue.py                     prints {"current": item, "queue": [item, ...], "context": "Liked Songs"}
                                         (item = {"name", "artists", "art", "uri", "ms"}), or {"error": "..."}
    spotify-queue.py skip <N> [URI]      skips up to N tracks, stopping when URI plays (to play the Nth queued one), then prints the queue

Sign-in uses PKCE, so only the app's client ID is needed (no secret). The Spotify app (developer.spotify.com)
must list the redirect URI http://127.0.0.1:8888/callback. Scopes: user-read-playback-state (queue, context) and
user-modify-playback-state (skip). The API can't remove or reorder queued tracks, nor jump straight to one: Spotify's
own "play this queued song" also skips the ones before it, which is what skip does.
The token is kept in ~/.local/share/neon-glass/spotify-token.json, readable only by you."""
import base64, hashlib, json, os, secrets, subprocess, sys, time, urllib.error, urllib.parse, urllib.request, webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer

TOKEN = os.path.expanduser("~/.local/share/neon-glass/spotify-token.json")
REDIRECT = "http://127.0.0.1:8888/callback"
SCOPE = "user-read-playback-state user-modify-playback-state"


def post_token(form):
    req = urllib.request.Request("https://accounts.spotify.com/api/token", urllib.parse.urlencode(form).encode(),
                                 {"Content-Type": "application/x-www-form-urlencoded"})
    with urllib.request.urlopen(req, timeout=10) as r:
        return json.load(r)


def save(client_id, t, old_refresh=None):
    os.makedirs(os.path.dirname(TOKEN), exist_ok=True)
    data = {"client_id": client_id, "access_token": t["access_token"],
            "refresh_token": t.get("refresh_token") or old_refresh, "expires": time.time() + t.get("expires_in", 3600) - 60}
    fd = os.open(TOKEN, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f)
    return data


def login(client_id):
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state = secrets.token_urlsafe(16)
    url = "https://accounts.spotify.com/authorize?" + urllib.parse.urlencode({
        "client_id": client_id, "response_type": "code", "redirect_uri": REDIRECT, "scope": SCOPE,
        "code_challenge_method": "S256", "code_challenge": challenge, "state": state})
    got = {}

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if q.get("state", [""])[0] == state:
                got.update({k: v[0] for k, v in q.items()})
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.end_headers()
            self.wfile.write("Signed in. You can close this tab.".encode() if "code" in got else b"Sign-in failed.")

        def log_message(self, *a):
            pass

    server = HTTPServer(("127.0.0.1", 8888), Handler)
    print("Opening the browser to sign in to Spotify. If it doesn't open, visit:\n" + url)
    webbrowser.open(url)
    while not got:
        server.handle_request()
    if "code" not in got:
        sys.exit("Sign-in failed: " + got.get("error", "unknown"))
    save(client_id, post_token({"grant_type": "authorization_code", "code": got["code"], "redirect_uri": REDIRECT,
                                "client_id": client_id, "code_verifier": verifier}))
    print("Saved. The NowPlaying card will show the queue.")


def access_token():
    with open(TOKEN) as f:
        t = json.load(f)
    if time.time() < t["expires"]:
        return t["access_token"]
    return save(t["client_id"], post_token({"grant_type": "refresh_token", "refresh_token": t["refresh_token"],
                                            "client_id": t["client_id"]}), t["refresh_token"])["access_token"]


def item(x):
    if x.get("type") == "episode":
        artists, images = x.get("show", {}).get("name", ""), x.get("images") or x.get("show", {}).get("images") or []
    else:
        artists, images = ", ".join(a["name"] for a in x.get("artists", [])), x.get("album", {}).get("images") or []
    art = min(images, key=lambda i: i.get("width") or 0)["url"] if images else ""   # the smallest (64 px) is enough
    return {"name": x.get("name", ""), "artists": artists, "art": art, "uri": x.get("uri", ""), "ms": x.get("duration_ms", 0)}


def api(path, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else b"" if method != "GET" else None
    req = urllib.request.Request("https://api.spotify.com/v1" + path, method=method, data=data,
                                 headers={"Authorization": "Bearer " + access_token(), "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=10) as r:
        reply = r.read()
    if method != "GET" or not reply:        # next and play answer with nothing or a bare id, not JSON
        return {}
    return json.loads(reply)


def context_name(ctx):
    """What the queue plays from: "Liked Songs", or the playlist's, album's or artist's name."""
    if not ctx:
        return ""
    if ctx.get("type") == "collection":
        return "Liked Songs"
    kind, _, cid = ctx.get("uri", "").rpartition(":")
    kind = kind.rpartition(":")[2]
    if kind not in ("playlist", "album", "artist", "show"):
        return ""
    try:
        return api(f"/{kind}s/{cid}" + ("?fields=name" if kind == "playlist" else "")).get("name", "")
    except (urllib.error.URLError, OSError):
        return ""


def guarded(fn):
    if not os.path.exists(TOKEN):
        return {"error": "login"}
    try:
        return fn()
    except urllib.error.HTTPError as e:
        return {"error": "login" if e.code in (400, 401) else "premium" if e.code == 403 else f"http {e.code}"}
    except (urllib.error.URLError, TimeoutError, OSError):
        return {"error": "offline"}


def queue():
    data, player = api("/me/player/queue"), api("/me/player")
    cur = data.get("currently_playing")
    return {"current": item(cur) if cur else None, "queue": [item(x) for x in data.get("queue") or [] if x],
            "context": context_name(player.get("context"))}


def playing():
    return ((api("/me/player/currently-playing") or {}).get("item") or {}).get("uri", "")   # item is null mid-skip


def mute(on):
    """Spotify's own audio stream, so the songs skipped over are not heard."""
    try:
        out = subprocess.run(["pactl", "-f", "json", "list", "sink-inputs"], capture_output=True, text=True).stdout
        for si in json.loads(out or "[]"):
            if si.get("properties", {}).get("application.name") == "Spotify":
                subprocess.run(["pactl", "set-sink-input-mute", str(si["index"]), "1" if on else "0"])
    except (OSError, ValueError):
        pass


def wait_for(cond, tries=20):
    for _ in range(tries):                  # up to 3 s
        time.sleep(0.15)
        if cond(playing()):
            return True
    return False


def skip(n, target=""):
    """Play the queued track target (a uri), n places ahead, dropping the songs before it, as Spotify's own Up Next.
    Shuffle off and the song from the playlist or album playing: jump there (play the context from that song).
    Otherwise press next until it plays, muted: a jump would reshuffle the context and bring the passed-over songs
    back, and "Add to queue" songs are not in it. Each skip waits until Spotify has moved on (sooner ones are dropped)."""
    player = api("/me/player") or {}
    ctx = player.get("context") or {}
    # a jump restarts the context from that song: shuffled, that reshuffles it and the songs passed over come back
    if target and not player.get("shuffle_state") and ctx.get("uri") and ":collection" not in ctx["uri"]:
        try:
            api("/me/player/play", "PUT", {"context_uri": ctx["uri"], "offset": {"uri": target}})
            if wait_for(lambda u: u == target):
                time.sleep(0.4)
                return queue()
        except urllib.error.HTTPError:
            pass                            # not in the context: an "Add to queue" song
    mute(True)
    try:
        for _ in range(n):
            before = playing()
            if target and before == target:
                break
            api("/me/player/next", "POST")
            wait_for(lambda u: u != before)
    finally:
        mute(False)
    time.sleep(0.4)
    return queue()

if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "login":
        login(sys.argv[2])
    elif len(sys.argv) == 1:
        print(json.dumps(guarded(queue)))
    elif len(sys.argv) in (3, 4) and sys.argv[1] == "skip" and sys.argv[2].isdigit():
        print(json.dumps(guarded(lambda: skip(min(int(sys.argv[2]), 25), sys.argv[3] if len(sys.argv) == 4 else ""))))
    else:
        sys.exit(__doc__)
