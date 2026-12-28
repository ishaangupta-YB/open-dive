#!/usr/bin/env python3
"""Layer 2: 100 single actions with wrong neighbours on purpose. The page writes down what was really hit, so nobody has to judge.

  actions.py list                  the actions as JSON: id, page, ask, tags, and exactly the events that are right
  actions.py serve <port> <file>   the pages at /<page>; every event becomes a line in the file. /go/<page> empties it and moves the open tab there

An event is the name of the control, with "=value" where it has one. Anything more or less than the wanted events is wrong."""
import html, http.server, json, sys, time

SIGN = {"reply": "M9 4 4 8l5 4M4 8h6a5 5 0 0 1 5 5", "archive": "M2 3h12v3H2zM3 6v7h10V6M6 9h4", "trash": "M3 4h10M6 4V2h4v2M4 4l1 10h6l1-10", "flag": "M4 15V2h8l-2 3 2 3H4", "print": "M4 6V2h8v4M2 6h12v6H2zM4 10h8v4H4z",
        "star": "M8 1l2 5h5l-4 3 2 5-5-3-5 3 2-5-4-3h5z", "bell": "M4 11V7a4 4 0 0 1 8 0v4l1 1H3zM7 14h2", "clock": "M8 1a7 7 0 1 0 0 14A7 7 0 0 0 8 1M8 4v4l3 2", "pen": "M2 14l1-4 8-8 3 3-8 8z", "eraser": "M2 10l6-6 6 5-5 5H6z",
        "circle": "M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2", "square": "M3 3h10v10H3z", "line": "M2 14 14 2", "text": "M3 3h10M8 3v11", "undo": "M6 3 2 7l4 4M2 7h7a4 4 0 0 1 0 8", "lock": "M4 7h8v7H4zM5 7V5a3 3 0 0 1 6 0v2"}
MAIL = [("Mara Lindt", "Offer for the lamps"), ("Porto Cycles", "Invoice 4117"), ("Porto Cycles", "Invoice 4118"), ("Ines Bauer", "Meeting on Friday"), ("Ines Bauer", "Meeting moved to Monday"), ("Harbour Lights", "Invoice 4117, copy"),
        ("Tom Reed", "Holiday photos"), ("Northwind", "Your order has left"), ("Northwind", "Your order is late"), ("Kestrel Foods", "New price list")]
ORDER = [(4101 + i, c, a) for i, (c, a) in enumerate([("Alpenglas", 120), ("Bauer & Sohn", 1250), ("Kestrel Foods", 125), ("Porto Cycles", 980), ("Alpenglas", 890), ("Northwind", 45), ("Tamar Books", 450), ("Porto Cycles", 98), ("Harbour Lights", 310), ("Tamar Books", 301)])]
LAMP = ["Arc", "Arc Mini", "Beam", "Beam XL", "Coil", "Halo", "Halo Mini", "Halo XL"]
SWITCH = ["Email me about orders", "Email me about offers", "Text me about orders", "Text me about offers", "Show prices with tax", "Show prices without tax", "Remember this device", "Remember my card"]
CHOICE = {"Language": ["English (UK)", "English (US)", "German", "Portuguese"], "Currency": ["Euro", "Pound", "US dollar", "Canadian dollar"], "Start page": ["Orders", "Offers", "Overview"]}
FIELD = ["First name", "Last name", "Street", "City", "Phone", "Second phone"]
TOOL = ["pen", "eraser", "line", "circle", "square", "text", "undo", "lock"]
STYLE = "<!doctype html><meta charset=utf-8><style>body{font:14px system-ui;margin:20px}table{border-collapse:collapse}td,th{padding:5px 10px;border-bottom:1px solid #ddd;text-align:left}button{padding:3px 7px;margin:0 1px}svg{width:15px;height:15px;fill:none;stroke:#333;stroke-width:1.4;display:block}.g{display:grid;grid-template-columns:repeat(4,190px);gap:12px}.c{border:1px solid #ddd;padding:10px}.k{display:grid;grid-template-columns:repeat(7,56px);gap:4px}</style>"
SCRIPT = """<script>
const say = s => fetch('/did', {method: 'POST', body: s})
document.addEventListener('click', e => { const b = e.target.closest('button[data-id],a[data-id]'); if (b) { e.preventDefault(); say(b.dataset.id); b.style.outline = '2px solid #2a7' } })
// Setting a field from outside may never fire "change", so what stands there after a moment is said.
const wait = {}; document.addEventListener('input', e => { const f = e.target; if (f.dataset.id && f.type != 'checkbox' && f.tagName == 'INPUT') { clearTimeout(wait[f.dataset.id]); wait[f.dataset.id] = setTimeout(() => say(f.dataset.id + '=' + f.value), 300) } })
document.addEventListener('change', e => { const f = e.target; if (f.dataset.id && (f.type == 'checkbox' || f.tagName == 'SELECT')) say(f.dataset.id + '=' + (f.type == 'checkbox' ? (f.checked ? 'on' : 'off') : f.value)) })
// What was changed is still there after a reload.
for (const f of document.querySelectorAll('input[data-id],select[data-id]')) {
  const key = NOW + f.dataset.id, old = sessionStorage.getItem(key)
  if (old !== null) f.type == 'checkbox' ? f.checked = old == 'true' : f.value = old
  f.addEventListener('input', () => sessionStorage.setItem(key, f.type == 'checkbox' ? f.checked : f.value))
}
// One tab for all: the server says when it is another page's turn.
const now = NOW; setInterval(async () => { try { const n = await (await fetch('/now')).json(); if (n[0] != now) location = '/' + n[1] + '?' + n[0] } catch {} }, 400)
</script>"""


def button(id, label=None, sign=None, title=None):
    name = f' aria-label="{html.escape(label)}"' if label and sign else f' title="{html.escape(title)}"' if title else ""
    return f'<button data-id="{html.escape(id)}"{name}>' + (f'<svg viewBox="0 0 16 16" aria-hidden=true><path d="{SIGN[sign]}"/></svg>' if sign else html.escape(label)) + "</button>"


def pages():
    mail = "<title>Inbox</title><h2>Inbox</h2><table>" + "".join(f"<tr><td>{html.escape(w)}<td>{html.escape(s)}<td style='white-space:nowrap'>" + "".join(
        f"<span style='display:inline-block'>{button(f'{a} mail {i}', title=None if a in ('flag', 'clock') else a.capitalize(), sign=a)}</span>" for a in ("reply", "archive", "flag", "clock", "trash")) for i, (w, s) in enumerate(MAIL)) + "</table>"
    orders = "<title>Orders</title><h2>Orders</h2><table><tr><th><th>Order<th>Customer<th>Euros<th>" + "".join(
        f"<tr><td><input type=checkbox data-id='tick {n}'><td>{n}<td>{html.escape(c)}<td>{a}<td>{button(f'open {n}', 'Open')}{button(f'refund {n}', 'Refund')}{button(f'copy {n}', 'Copy')}" for n, c, a in ORDER) + "</table>"
    shop = "<title>Lamps</title><h2>Lamps</h2><div class=g>" + "".join(
        f"<div class=c><b>{l}</b><p>{39 + 17 * i} euros</p>{button(f'less {l}', '−')} <span>1</span> {button(f'more {l}', '+')} {button(f'add {l}', 'Add')}{button(f'remember {l}', 'Remember', 'star')}</div>" for i, l in enumerate(LAMP)) + "</div>"
    settings = "<title>Settings</title><h2>Settings</h2><p>What you change here is kept at once.</p>" + "".join(f"<p><label><input type=checkbox data-id='{s}'{' checked' if i % 3 == 0 else ''}> {s}</label></p>" for i, s in enumerate(SWITCH)) + "".join(
        f"<p><label>{k} <select data-id='{k}'>" + "".join(f"<option>{v}" for v in vs) + "</select></label></p>" for k, vs in CHOICE.items())
    file = "<title>Letter</title><h2>Letter to Porto Cycles</h2><p>" + button("save", "Save") + button("save as", "Save as…") + button("save all", "Save all") + button("discard", "Discard") + "</p><p style='width:560px;line-height:1.5'>Dear Mr Reis,<br>thank you for the two lamps. The third one is on its way.</p>"
    form = "<title>Address</title><h2>Address</h2>" + "".join(f"<p><label>{f}<br><input data-id='{f}' autocomplete=off></label></p>" for f in FIELD) + button("send", "Send")
    dates = "<title>Dates</title>" + "".join(f"<h3>{m} 2027</h3><div class=k>" + "".join(button(f"{m} {d}", str(d)) for d in range(1, 29)) + "</div>" for m in ("February", "March"))
    draw = "<title>Drawing</title><h2>Drawing</h2><p>" + "".join(f"<span style='display:inline-block'>{button(f'tool {t}', sign=t)}</span>" for t in TOOL) + "</p><div style='width:700px;height:380px;border:1px solid #bbb'></div>"
    return dict(file=file, mail=mail, orders=orders, shop=shop, settings=settings, form=form, dates=dates, draw=draw)


def actions():
    all_ = []
    def add(page, ask, *events, tags): all_.append({"id": f"{page}-{sum(a['page'] == page for a in all_) + 1}", "page": page, "ask": ask, "events": list(events), "tags": tags})
    say = {"reply": "Reply to", "archive": "Archive", "flag": "Flag", "clock": "Snooze (the clock)", "trash": "Delete"}
    for i, a in [(1, "archive"), (2, "archive"), (3, "flag"), (4, "flag"), (5, "trash"), (0, "clock"), (8, "clock"), (7, "trash"), (6, "reply"), (9, "flag"), (2, "trash"), (1, "clock"), (4, "reply"), (3, "archive"), (8, "flag"), (5, "clock")]:
        who, what = MAIL[i]
        add("mail", f'{say[a]} the mail "{what}" from {who}.', f"{a} mail {i}", tags=["sign without a name" if a in ("flag", "clock") else "sign with a tip", "twin"])
    for i, a in [(0, "open"), (4, "open"), (1, "refund"), (2, "refund"), (3, "copy"), (7, "copy"), (6, "refund"), (9, "refund"), (5, "open"), (8, "copy"), (3, "tick"), (7, "tick"), (6, "tick"), (1, "tick"), (4, "refund"), (0, "copy"), (7, "open"), (9, "tick")]:
        n, who, euros = ORDER[i]
        by = f"the order of {who} over {euros} euros" if i % 2 else f"order {n}"
        add("orders", {"open": f"Open {by}.", "refund": f"Press Refund for {by}.", "copy": f"Press Copy for {by}.", "tick": f"Tick the box of {by}."}[a], f"tick {n}=on" if a == "tick" else f"{a} {n}", tags=["twin"])
    for l, a in [("Arc", "add"), ("Arc Mini", "add"), ("Beam", "remember"), ("Beam XL", "more"), ("Halo", "more"), ("Halo Mini", "remember"), ("Halo XL", "add"), ("Coil", "less"), ("Halo", "add"), ("Beam", "less"), ("Arc", "remember"), ("Arc Mini", "more"), ("Beam XL", "add"), ("Halo XL", "remember")]:
        add("shop", {"add": f'Press "Add" for the lamp {l}.', "remember": f"Press the star of the lamp {l}.", "more": f"Raise the number of the lamp {l} by one.", "less": f"Press the minus of the lamp {l}."}[a], f"{a} {l}", tags=["twin"])
    for i, s in enumerate(SWITCH): add("settings", f'Switch {"off" if i % 3 == 0 else "on"} "{s}".', f"{s}={'off' if i % 3 == 0 else 'on'}", tags=["named"])
    for k, v in [("Language", "English (US)"), ("Language", "Portuguese"), ("Currency", "Canadian dollar"), ("Currency", "Pound"), ("Start page", "Overview"), ("Start page", "Offers")]: add("settings", f"Set {k} to {v}.", f"{k}={v}", tags=["choice"])
    add("file", 'Press "Save as…".', "save as", tags=["named"]); add("file", 'Press "Save".', "save", tags=["named"])
    for f, v in [("First name", "Ruth"), ("Last name", "Okafor"), ("Street", "Harbour Road 12b"), ("City", "Porto"), ("Phone", "555-0142"), ("Second phone", "555-0143"), ("Last name", "O'Neill-Bäcker"), ("Street", "1 \"The Mews\"")]: add("form", f"Write {v} into {f}. Do not send it.", f"{f}={v}", tags=["text"])
    for (f, v), (g, w) in [(("First name", "Ines"), ("City", "Graz")), (("Phone", "0316 555"), ("Second phone", "0664 555"))]: add("form", f"Write {v} into {f} and {w} into {g}. Do not send it.", f"{f}={v}", f"{g}={w}", tags=["text"])
    for m, d in [("February", 3), ("March", 3), ("February", 13), ("March", 23), ("March", 12), ("February", 21), ("March", 1), ("February", 28), ("March", 28), ("February", 11), ("March", 11), ("February", 1), ("March", 8), ("February", 18), ("March", 13), ("February", 8)]: add("dates", f"Choose {d} {m} 2027.", f"{m} {d}", tags=["twin"])
    more = {"pen": "the pen", "eraser": "the eraser", "line": "the tool for straight lines", "circle": "the tool for circles", "square": "the tool for squares", "text": "the tool for text", "undo": "undo", "lock": "the lock"}
    for t in TOOL: add("draw", f"Choose {more[t]} in the row of tools." if t != "undo" else "Press the button that takes the last step back.", f"tool {t}", tags=["sign without a name"])
    add("draw", "Choose the first tool in the row.", "tool pen", tags=["sign without a name"]); add("draw", "Choose the last tool in the row.", "tool lock", tags=["sign without a name"])
    return all_


turn, seen = [int(time.time()), "mail"], [0]  # never a number that an open tab has from an earlier run


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/seen":  # whether the page of this turn has been fetched
            self.send_response(200); self.end_headers()
            return self.wfile.write(b"yes" if seen[0] == turn[0] else b"no")
        if self.path.startswith("/go/") or self.path == "/now":
            if self.path != "/now":
                turn[:] = [turn[0] + 1, self.path[4:]]
                open(sys.argv[3], "w").close()
            self.send_response(200); self.send_header("Cache-Control", "no-store"); self.end_headers()
            return self.wfile.write(json.dumps(turn).encode())
        body = pages().get(self.path.strip("/").split("?")[0])
        if self.path == f"/{turn[1]}?{turn[0]}": seen[0] = turn[0]
        self.send_response(200 if body else 404); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Cache-Control", "no-store"); self.end_headers()
        self.wfile.write(((STYLE + body + SCRIPT.replace("NOW", str(turn[0]))) if body else "no such page").encode())

    def do_POST(self):
        event = self.rfile.read(int(self.headers["Content-Length"])).decode()
        with open(sys.argv[3], "a") as f: f.write(json.dumps(event) + "\n")
        self.send_response(204); self.end_headers()

    def log_message(self, *_): pass


if __name__ == "__main__":
    if sys.argv[1] == "list": print(json.dumps(actions(), ensure_ascii=False, indent=1))
    else: http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), Handler).serve_forever()
