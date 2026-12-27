#!/usr/bin/python3
"""Makes the made-up things that the screens of eval/divemac show, always the same ones: content.py <folder>."""
import pathlib, random, sys

to = pathlib.Path(sys.argv[1]); to.mkdir(parents=True, exist_ok=True)
rnd = random.Random(1227)
STYLE = "<meta charset=utf-8><style>body{font:14px -apple-system;margin:24px;color:#222}table{border-collapse:collapse}td,th{border-bottom:1px solid #ddd;padding:7px 14px;text-align:left}button{padding:5px 10px}.bar button{width:34px;height:30px;padding:0}svg{width:16px;height:16px;stroke:#444;fill:none;stroke-width:1.6}</style>"
ICON = {"print": "M4 6V2h8v4M4 12H2V6h12v6h-2M4 9h8v5H4z", "reload": "M13 8a5 5 0 1 1-1.5-3.5M13 2v3h-3", "star": "M8 2l2 4 4 .6-3 3 .7 4.4L8 12l-3.700 2 .7-4.400-3-3 4-.6z", "trash": "M3 4h10M6 4V2h4v2M4 4l1 10h6l1-10",
        "archive": "M2 3h12v3H2zM3 6v8h10V6M6 9h4", "flag": "M4 14V2h8l-2 3 2 3H4", "reply": "M7 4L3 8l4 4M3 8h7c2 0 3 2 3 4", "forward": "M9 4l4 4-4 4M13 8H6c-2 0-3 2-3 4", "clip": "M11 5l-5 5a2 2 0 0 0 3 3l5-6a3 3 0 0 0-5-4L4 9", "gear": "M8 5a3 3 0 1 0 0 6 3 3 0 0 0 0-6M8 1v2M8 13v2M1 8h2M13 8h2"}


def icon(name, named): return f'<button {"aria-label" if named else "title"}="{name.capitalize()}"><svg viewBox="0 0 16 16"><path d="{ICON[name]}"/></svg></button>'


firms = ["Northwind", "Alpenglas", "Porto Cycles", "Bauer & Sohn", "Blue Whale", "Kestrel Foods", "Maple Works", "Sunda Travel", "Orbit Labs", "Quarry Lane"]
states = ["Paid", "Open", "Late", "Sent"]
rows = [(4100 + i, rnd.choice(firms), f"{rnd.randint(1, 28):02d} {rnd.choice(['Oct', 'Nov', 'Dec'])}", round(rnd.uniform(12, 4900), 2), rnd.choice(states)) for i in range(60)]
(to / "orders.html").write_text(STYLE + "<title>Orders</title><h2>Orders</h2><p>60 orders, newest last. <input placeholder='Search orders'> <button>Export</button></p><table><tr><th>No.<th>Customer<th>Date<th>Total<th>State<th></tr>"
    + "".join(f"<tr><td>{n}<td>{c.replace('&', '&amp;')}<td>{d}<td>{t:,.2f} €<td>{s}<td><button>Edit</button> <button>Delete</button></tr>" for n, c, d, t, s in rows) + "</table>")
people = ["Ann Lee", "Marcus Webb", "Priya Shah", "Tom Ferro", "Dana Fox", "Ruth Okafor", "Joao Reis", "Ines Bauer"]
subjects = ["Lunch on Tuesday?", "Slides for the review", "Parking permit", "Invoice 2026-118", "New lamp for the hall", "Trip to Lisbon", "Notes from Monday", "The small room"]
(to / "mail.html").write_text(STYLE + "<title>Inbox</title><div class=bar>" + "".join(icon(n, False) for n in ["reply", "forward", "archive", "trash", "flag", "print", "reload", "star", "clip", "gear"]) + "</div><h2>Inbox</h2><table>"
    + "".join(f"<tr><td><input type=checkbox><td><b>{p}</b><td>{s}<td>{h}:{rnd.randint(0, 59):02d}</tr>" for p, s, h in zip(people, subjects, range(9, 17)))
    + "</table><h3>Lunch on Tuesday?</h3><p>Hi, does Tuesday at noon work for you? The place by the river has a table for six, and Marcus brings the slides. Please tell me by Monday evening. If it rains we meet at the office, room 4.12, and order something.</p>")
(to / "settings.html").write_text(STYLE + "<title>Account settings</title><h2>Account settings</h2><p><label>Name <input value='Ruth Okafor'></label></p><p><label>Email <input value='ruth@northwind.example'></label></p><p><label>Language <select><option>English<option>German<option>Portuguese</select></label></p>"
    "<p><label><input type=checkbox checked> Send me a weekly summary</label></p><p><label><input type=checkbox> Show my status to others</label></p><p><label><input type=radio name=t checked> Light</label> <label><input type=radio name=t> Dark</label></p><p><button>Save changes</button> <button disabled>Undo</button> <button>Close account…</button></p>"
    "<dialog open style='border:1px solid #888;border-radius:8px;padding:20px;position:fixed;top:180px;left:300px'><h3>Leave without saving?</h3><p>Your changes to Language are not saved yet.</p><button>Stay</button> <button>Leave</button></dialog>")
(to / "shop.html").write_text(STYLE + "<title>Lamps</title><h2>Lamps</h2><p>Sort by <select><option>Price<option>Name</select> <button>Basket (2)</button></p><div style='display:grid;grid-template-columns:repeat(4,1fr);gap:16px'>"
    + "".join(f"<div style='border:1px solid #ddd;border-radius:8px;padding:12px'><div style='height:70px;background:hsl({i * 41 % 360} 60% 80%)'></div><b>{n}</b><br>{p:.2f} €<br><small>{l}</small><br><button>Add to basket</button></div>"
              for i, (n, p, l) in enumerate([("Arc", 129, "In stock"), ("Beam", 89.5, "In stock"), ("Coil", 45, "3 left"), ("Dome", 210, "In stock"), ("Echo", 64.9, "Sold out"), ("Flux", 39, "In stock"), ("Glow", 99, "In stock"), ("Halo", 175, "1 left")])) + "</div>")
(to / "Letter.txt").write_text("Dear Ms Okafor,\n\nthank you for your order 4117. The eight chairs leave our house on Friday, 8 January, and reach you by the 12th.\nThe open amount is 1,184.00 euros. Please pay it within 14 days and quote the number 2026-118.\n\nThe second lamp is not in stock before March. Shall we send it later, or give you the money back?\n\nKind regards\nInes Bauer\nBauer & Sohn, Lindenweg 4, Graz\n")
(to / "Packing list.rtf").write_text(r"{\rtf1\ansi{\fonttbl\f0 Helvetica;}\f0\fs32\b Packing list\b0\fs24\par\par Tent, for three\par Rope, 20 m\par Two torches\par First aid box\par Map of the lake\par}")
(to / "Budget.csv").write_text("Month,Rent,Food,Travel,Other\n" + "\n".join(f"{m},{950 + 10 * (i > 5)},{rnd.randint(280, 460)},{rnd.randint(20, 380)},{rnd.randint(40, 210)}" for i, m in enumerate("January February March April May June July August September October November December".split())) + "\n")
files = to / "Projects"; files.mkdir(exist_ok=True)
for name in ["Budget 2026.csv", "Budget 2025.csv", "Contract final.txt", "Contract final 2.txt", "beach.png", "beach 2.png", "Minutes.txt", "logo.svg", "setup.zip", "Read me.txt"]: (files / name).write_text(name)
for name in ["Archive", "Clients", "Photos"]: (files / name).mkdir(exist_ok=True)
code = to / "code"; code.mkdir(exist_ok=True)
(code / "stock.py").write_text('"""How many of each lamp are left."""\n\nSTOCK = {"Arc": 12, "Beam": 7, "Coil": 3, "Halo": 1}\n\n\ndef left(name: str) -> int:\n    return STOCK.get(name, 0)\n\n\ndef sell(name: str, n: int = 1) -> None:\n    if left(name) < n:\n        raise ValueError(f"only {left(name)} of {name} left")\n    STOCK[name] -= n\n')
(code / "README.md").write_text("# Stock\n\nRun `python3 stock.py`.\n")
