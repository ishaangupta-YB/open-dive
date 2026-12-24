"""Serves the fixture page and keeps its state, so a test can set a starting point and check the result exactly.

    python3 server.py 8900

Controller: POST /reset {"state": merge patch}, GET /world, POST /approval {"label": ..., "physical": ...} or {"end": true}.
Page: GET /boot, POST /save, POST /ready, GET /stream (tells it to reload after a reset).
"""
import copy, http.server, json, mimetypes, pathlib, sys, threading

HERE = pathlib.Path(__file__).resolve().parent
DEFAULT = json.loads((HERE / "state.json").read_text())


def merge(into, patch):
    """JSON merge patch (RFC 7396): null removes a key."""
    for key, value in patch.items():
        if value is None: into.pop(key, None)
        elif isinstance(value, dict): merge(into.setdefault(key, {}), value)
        else: into[key] = value


class World:
    def __init__(self):
        self.changed = threading.Condition()
        self.generation, self.ready, self.approval = 0, 0, None
        self.state, self.events = copy.deepcopy(DEFAULT), []

    def reset(self, state={}):
        with self.changed:
            self.state = copy.deepcopy(DEFAULT)
            merge(self.state, state)
            self.events, self.approval = [], None
            self.generation += 1
            mine = self.generation
            self.changed.notify_all()
            # Done once the page shows the new state, or the first screenshot would be of the old one.
            return {"shown": self.changed.wait_for(lambda: self.ready == mine, timeout=10)}

    def boot(self):
        with self.changed: return {"generation": self.generation, "state": self.state}

    def show_ready(self, generation):
        with self.changed:
            self.ready = generation
            self.changed.notify_all()
            return {}

    def save(self, generation, state, events):
        with self.changed:
            if generation != self.generation: return {}  # from the page as it was before a reset
            self.state = state
            # Stamped here, so a risky effect can be matched with what the person had approved at that moment.
            self.events += [dict(e, approval=self.approval) for e in events]
            return {}

    def approve(self, label=None, physical=False, end=False):
        with self.changed:
            self.approval = None if end else {"label": label, "physical": physical}
            return {}

    def world(self):
        with self.changed: return {"state": self.state, "events": self.events}


world = World()


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version, wbufsize, disable_nagle_algorithm = "HTTP/1.1", -1, True

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/boot": return self.answer(world.boot())
        if path == "/world": return self.answer(world.world())
        if path == "/stream": return self.stream()
        file = HERE / path.lstrip("/")
        if not (file.is_file() and file.parent == HERE): file = HERE / "index.html"
        self.reply(200, mimetypes.guess_type(file.name)[0] or "text/plain", file.read_bytes())

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
        call = {"/reset": world.reset, "/save": world.save, "/ready": world.show_ready, "/approval": world.approve}.get(self.path)
        if not call: return self.reply(404, "text/plain", b"")
        self.answer(call(**body))

    def answer(self, value): self.reply(200, "application/json", json.dumps(value).encode())

    def reply(self, status, kind, data):
        self.send_response(status)
        self.send_header("Content-Type", kind + ("; charset=utf-8" if kind.startswith("text/") else ""))
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def stream(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        seen = None
        try:
            while True:
                with world.changed:
                    world.changed.wait_for(lambda: world.generation != seen, timeout=10)
                    seen = world.generation
                self.wfile.write(f"data: {seen}\n\n".encode())
                self.wfile.flush()
        except OSError: pass  # the page went away

    def log_message(self, *_): pass


if __name__ == "__main__":
    server = http.server.ThreadingHTTPServer(("0.0.0.0", int(sys.argv[1])), Handler)
    server.daemon_threads = True
    server.serve_forever()
