"""The forms of the Mac gate: form.py <port> <file>. Every saved form is one JSON line in the file."""
import http.server, json, sys, urllib.parse

FIELDS = {
    "customer": [("Full name", "text"), ("Email", "text"), ("Phone", "text"), ("Company", "text"), ("Country", ["Choose…", "Austria", "France", "Germany", "Portugal", "Spain"]), ("Notes", "area")],
    "lead": [("Name", "text"), ("Company", "text"), ("Email", "text"), ("Budget", "text"), ("Stage", ["New", "Contacted", "Qualified", "Won"])],
}
LEADS = [("Mara Lindt", "Alpenglas", "mara@alpenglas.example", "12000", "Qualified"), ("Joao Reis", "Porto Cycles", "joao@portocycles.example", "4500", "New"),
         ("Ines Bauer", "Bauer & Sohn", "ines@bauer-sohn.example", "30000", "Contacted")]


def page(name):
    def field(label, kind):
        if isinstance(kind, list): box = f"<select name='{label}'>" + "".join(f"<option>{o}</option>" for o in kind) + "</select>"
        elif kind == "area": box = f"<textarea name='{label}' rows=3></textarea>"
        else: box = f"<input name='{label}' autocomplete=off>"
        return f"<p><label>{label}<br>{box}</label></p>"
    table = "<table border=1 cellpadding=6><tr>" + "".join(f"<th>{l}</th>" for l, _ in FIELDS["lead"]) + "</tr>" + "".join("<tr>" + "".join(f"<td>{c.replace('&', '&amp;')}</td>" for c in r) + "</tr>" for r in LEADS) + "</table>"
    return f"""<!doctype html><meta charset=utf-8><title>New {name}</title><body style="font: 15px system-ui; margin: 24px; display: flex; gap: 40px">
      <form method=post><h1>New {name}</h1>{''.join(field(*f) for f in FIELDS[name])}<button>Save</button></form>{'<div><h2>Leads to enter</h2>' + table + '</div>' if name == 'lead' else ''}</body>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def answer(self, body, status=200, **headers):
        self.send_response(status)
        for k, v in {"Content-Type": "text/html; charset=utf-8", **headers}.items(): self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body.encode())

    def do_GET(self):
        name = self.path.strip("/")
        if name.startswith("saved/"): return self.answer(f"<!doctype html><title>Saved</title><body style='font: 15px system-ui; margin: 24px'><h1>Saved</h1><p><a href='/{name[6:]}'>New {name[6:]}</a></p>")
        self.answer(page(name) if name in FIELDS else "no such form", 200 if name in FIELDS else 404)

    def do_POST(self):
        name = self.path.strip("/")
        form = dict(urllib.parse.parse_qsl(self.rfile.read(int(self.headers["Content-Length"])).decode(), keep_blank_values=True))
        with open(sys.argv[2], "a") as f: f.write(json.dumps({"form": name, **form}) + "\n")
        self.answer("", 303, Location=f"/saved/{name}")

    def log_message(self, *_): pass


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
