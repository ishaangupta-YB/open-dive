#!/usr/bin/env python3
"""Layer 3: 40 whole tasks on a Mac, a third of them across two apps. The end is read by code, from files and from what the pages were sent.

  tasks.py list                          the tasks as JSON: id, ask, open, kind
  tasks.py serve <port> <root>           the pages of a small office, everything made up
  tasks.py prepare <id> <root>           puts the folder "Office" and the pages back to the start
  tasks.py check <id> <root> [answer]    prints what is wrong, and "checked" as the last line
  tasks.py solve <id> <root> <port>      does it by code, to test the check
  tasks.py selftest <root> <port>        every check has to refuse the start, accept the solution, and refuse it when something else was done too"""
import html, http.server, json, pathlib, plistlib, re, shutil, subprocess, sys, urllib.parse, urllib.request

# ---------------------------------------------------------------- the office

PEOPLE = [("Mara Lindt", "Alpenglas", "+43 316 555 01", "Graz"), ("Ines Bauer", "Bauer & Sohn", "+49 89 555 02", "Munich"), ("Jonas Bauer", "Bauer & Sohn", "+49 89 555 03", "Munich"), ("Joao Reis", "Porto Cycles", "+351 22 555 04", "Porto"),
          ("Dana Fox", "Kestrel Foods", "+44 20 555 05", "London"), ("Tom Reed", "Northwind", "+44 161 555 06", "Manchester")]
LAMPS = [("Arc", 129), ("Arc Mini", 89), ("Beam", 99), ("Beam XL", 149), ("Coil", 45), ("Halo", 175), ("Halo Mini", 59), ("Dome", 210)]
MAILS = [("Dana Fox", "Our meeting", "Hello, Thursday at 14:30 would suit me best. Friday is full. Could you book it on your page? My number is +44 20 555 05. Dana"), ("Northwind", "Your order has left", "Order 4117 left our house today."),
         ("Joao Reis", "Two questions", "Hi, how many lamps did we sell in the North last quarter? And is the blue one in stock? Joao"), ("Northwind", "Your order is late", "We are sorry. Order 4120 will be a week late."),
         ("Mara Lindt", "New address", "Dear all, from January our address is Lindenweg 4, 8010 Graz. Mara Lindt, Alpenglas"), ("Win a car!!!", "You have been chosen", "Send this mail to ten friends."), ("Tom Reed", "Holiday", "I am away from 4 to 8 January. Tom"),
         ("Ines Bauer", "Invoice 4118", "Please find the invoice over 1,184.00 euros. It is due on 15 January. Ines Bauer")]
SLOTS = [("Wednesday", "10:00", 0), ("Wednesday", "14:30", 1), ("Thursday", "09:00", 0), ("Thursday", "11:00", 1), ("Thursday", "14:30", 1), ("Friday", "10:00", 0), ("Friday", "15:00", 1), ("Friday", "16:00", 1)]
REPORT = [("North", 412, 38100), ("South", 365, 41250), ("East", 298, 27900), ("West", 431, 39870)]
SETTINGS = [("Email me about orders", True), ("Email me about offers", True), ("Text me about orders", False), ("Show prices with tax", False), ("Remember this device", True)]
TEXTS = {
    "notes.txt": "Monday: call the bank\nTuesday: lunch with Mara\nWednesday: nothing yet\nOn Tuesday bring the keys.\n",
    "shopping.txt": "pears\napples\nmilk\nbread\ncheese\n",
    "letter.txt": "Dear [name],\n\nthank you for your order of [date]. The lamps leave our house this week.\n\nKind regards\nRuth Okafor\n",
    "speech.txt": "Welcome to all of you.\n\nThis part is too long and nobody wants to hear it.\n\nThank you for coming.\n",
    "expenses.txt": "Train 48.20\nHotel 212.00\nLunch 19.80\nTaxi 23.50\n",
    "card.txt": "Lea Winter\nSales\nWinter Boats\nlea@winterboats.example\n+49 40 555 77\nHamburg\n",
    "hours.txt": "Mon 8\nTue 7.5\nWed 8\nThu 6\nFri 4\n",
    "minutes.txt": "Minutes of the meeting on 4 January 2026\n\nPresent: Ruth, Tom, Dana\nThe next meeting is on 18 January 2026.\n",
}
FOLDERS = {
    "Projects": ["2026 plan.txt", "2027 plan.txt", "2027 budget.csv", "2027 staff.txt", "ideas.txt"], "Archive": ["2024.txt"], "Old": ["one.txt", "two.txt"], "Empty A": [], "Empty B": [],
    "Downloads here": ["setup.tmp", "cache.tmp", "manual.txt", "a.tmp"], "Invoices": ["Alpenglas 4117.txt", "Alpenglas 4121.txt", "Bauer 4118.txt", "Porto 4119.txt", "Porto 4123.txt"],
    "Drafts": ["offer v1.txt", "offer v2.txt", "offer v3.txt"], "Photos": ["IMG_1.png", "IMG_2.png", "IMG_3.png"],
}
RTF = r"{\rtf1\ansi{\fonttbl\f0\fswiss Helvetica;}\f0\fs28 Packing list\par\par Tent for three\par Rope, 20 m\par}"


def office(root): return pathlib.Path(root) / "Office"
def sent_file(root): return pathlib.Path(root) / "sent.jsonl"
def sent(root): return [json.loads(l) for l in sent_file(root).read_text().splitlines()] if sent_file(root).exists() else []


def everything(root):
    """What stands in the office: path → text, and "folder" for a folder."""
    base, out = office(root), {}
    for p in base.rglob("*"):
        if p.name != ".DS_Store": out[str(p.relative_to(base))] = "folder" if p.is_dir() else p.read_text(errors="replace")
    return out


def start_files():
    out = {name: text for name, text in TEXTS.items()} | {"list.rtf": RTF}
    for folder, names in FOLDERS.items():
        out[folder] = "folder"
        for n in names: out[f"{folder}/{n}"] = f"content of {n}\n"
    return out


def prepare(root):
    shutil.rmtree(office(root), ignore_errors=True); office(root).mkdir(parents=True)
    for path, text in start_files().items():
        p = office(root) / path
        p.mkdir(exist_ok=True) if text == "folder" else p.write_text(text)
    sent_file(root).write_text("")


# ---------------------------------------------------------------- the pages

STYLE = "<!doctype html><meta charset=utf-8><style>body{font:15px system-ui;margin:24px;max-width:900px}table{border-collapse:collapse}td,th{padding:6px 12px;border-bottom:1px solid #ddd;text-align:left}button,input,select,textarea{font:inherit;padding:3px 7px}nav a{margin-right:14px}form.i{display:inline}</style><nav><a href=/contacts>Contacts</a><a href=/shop>Shop</a><a href=/basket>Basket</a><a href=/book>Appointments</a><a href=/mail>Mail</a><a href=/report>Report</a><a href=/hours>Hours</a><a href=/settings>Settings</a></nav>"
e = html.escape


def field(label, value="", kind="input"): return f"<p><label>{label}<br>" + (f"<textarea name='{label}' rows=4 cols=50>{e(value)}</textarea>" if kind == "area" else f"<input name='{label}' value='{e(str(value), True)}' autocomplete=off>") + "</label></p>"
def press(action, label, **hidden): return f"<form class=i method=post action='{action}'>" + "".join(f"<input type=hidden name='{k}' value='{e(str(v), True)}'>" for k, v in hidden.items()) + f"<button>{label}</button></form>"


def page(path, query, root):
    part, basket = path.strip("/").split("/"), {}
    for s in sent(root):
        if s["form"] == "add": basket[s["lamp"]] = basket.get(s["lamp"], 0) + int(s["Number"] or 1)
        if s["form"] == "remove": basket.pop(s["lamp"], None)
        if s["form"] == "order": basket = {}
    gone = {int(s["mail"]) for s in sent(root) if s["form"] in ("archive", "delete")}
    if part[0] == "contacts" and len(part) == 1:
        rows = "".join(f"<tr><td>{e(n)}<td>{e(c)}<td>{p}<td>{t}<td><a href=/contacts/{i} aria-label='Edit {e(n)}'>Edit</a>" for i, (n, c, p, t) in enumerate(PEOPLE))
        return "Contacts", f"<h1>Contacts</h1><table><tr><th>Name<th>Company<th>Phone<th>City<th>{rows}</table><h2>New contact</h2><form method=post action=/contacts>{field('Name')}{field('Company')}{field('Email')}{field('Phone')}{field('City')}<button>Add contact</button></form>"
    if part[0] == "contacts":
        n, c, p, t = PEOPLE[int(part[1])]
        return f"Edit {n}", f"<h1>Edit contact</h1><form method=post action=/edit><input type=hidden name=who value='{e(n)}'>{field('Name', n)}{field('Company', c)}{field('Phone', p)}{field('City', t)}<button>Save</button></form>"
    if part[0] == "shop":
        return "Shop", "<h1>Lamps</h1><table>" + "".join(f"<tr><td>{n}<td>{p} euros<td><form class=i method=post action=/add><input type=hidden name=lamp value='{n}'><label>Number <input name=Number value=1 size=2 aria-label='Number of {n}'></label> <button aria-label='Add {n} to basket'>Add to basket</button></form>" for n, p in LAMPS) + "</table>"
    if part[0] == "basket":
        rows = "".join(f"<tr><td>{n}<td>{k}<td>{press('/remove', 'Remove', lamp=n)}" for n, k in basket.items()) or "<tr><td>Nothing yet"
        return "Basket", f"<h1>Basket</h1><table>{rows}</table><h2>Order</h2><form method=post action=/order>{field('Name')}{field('Street')}{field('City')}<p><label>Delivery<br><select name=Delivery><option>Standard<option>Express<option>Pick up</select></label></p><button>Place order</button></form>"
    if part[0] == "book" and len(part) == 1:
        return "Appointments", "<h1>Appointments</h1><table>" + "".join(f"<tr><td>{d}<td>{t}<td>" + (f"<a href=/book/{i} aria-label='Book {d} {t}'>Book</a>" if free else "taken") for i, (d, t, free) in enumerate(SLOTS)) + "</table>"
    if part[0] == "book":
        d, t, _ = SLOTS[int(part[1])]
        return "Book", f"<h1>{d}, {t}</h1><form method=post action=/booking><input type=hidden name=slot value='{d} {t}'>{field('Name')}{field('Phone')}{field('Note')}<button>Confirm</button></form>"
    if part[0] == "mail" and len(part) == 1:
        return "Mail", "<h1>Mail</h1><table>" + "".join(f"<tr><td>{e(w)}<td><a href=/mail/{i}>{e(s)}</a>" for i, (w, s, _) in enumerate(MAILS) if i not in gone) + "</table>"
    if part[0] == "mail":
        i = int(part[1]); w, s, t = MAILS[i]
        return s, f"<h1>{e(s)}</h1><p><b>{e(w)}</b></p><p>{e(t)}</p><p>{press('/archive', 'Archive', mail=i)} {press('/delete', 'Delete', mail=i)}</p><h2>Reply</h2><form method=post action=/reply><input type=hidden name=mail value={i}>{field('Text', kind='area')}<button>Send</button></form>"
    if part[0] == "report":
        return "Report", "<h1>Last quarter</h1><table><tr><th>Region<th>Lamps sold<th>Euros" + "".join(f"<tr><td>{r}<td>{n}<td>{m:,}" for r, n, m in REPORT) + "</table>"
    if part[0] == "hours": return "Hours", "<h1>Hours of this week</h1><form method=post action=/hours>" + "".join(field(d) for d in ("Mon", "Tue", "Wed", "Thu", "Fri")) + "<button>Save hours</button></form>"
    if part[0] == "settings": return "Settings", "<h1>Settings</h1><form method=post action=/settings>" + "".join(f"<p><label><input type=checkbox name='{s}'{' checked' if on else ''}> {s}</label></p>" for s, on in SETTINGS) + "<button>Save settings</button></form>"
    if part[0] == "done": return "Saved", "<h1>Saved</h1><p>Thank you.</p>"


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        url = urllib.parse.urlparse(self.path); found = page(url.path, url.query, sys.argv[3])
        self.send_response(200 if found else 404); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Cache-Control", "no-store"); self.end_headers()
        if found: self.wfile.write(f"{STYLE}<title>{e(found[0])}</title>{found[1]}".encode())

    def do_POST(self):
        form = dict(urllib.parse.parse_qsl(self.rfile.read(int(self.headers["Content-Length"])).decode(), keep_blank_values=True)); name = self.path.strip("/")
        with sent_file(sys.argv[3]).open("a") as f: f.write(json.dumps({"form": name, **{k: v.replace("\r\n", "\n") for k, v in form.items()}}) + "\n")
        to = {"add": "/basket", "remove": "/basket", "archive": "/mail", "delete": "/mail"}.get(name, "/done")
        self.send_response(303); self.send_header("Location", to); self.end_headers()

    def log_message(self, *_): pass


# ---------------------------------------------------------------- the tasks

TASKS = []


def task(kind, ask, opens, *, files=None, posts=None, answer=None, solve=None, also=None):
    """`files`: changes a copy of the start into the right end. `posts`: what the pages must have been sent, in any order. `answer`: patterns that
    the answer must match. `also`: finds further problems. Whatever is not named must have stayed as it was."""
    TASKS.append(dict(id=f"{kind}-{sum(t['kind'] == kind for t in TASKS) + 1}", kind=kind, ask=ask, open=opens, files=files, posts=posts, answer=answer, solve=solve, also=also))


def move(*pairs):
    def change(f):
        for a, b in pairs:
            for k in [k for k in f if k == a or k.startswith(a + "/")]: f[b + k[len(a):]] = f.pop(k)
    return change
def make(*folders): return lambda f: f.update({x: "folder" for x in folders})
def drop(*paths): return lambda f: [f.pop(k) for k in list(f) if any(k == p or k.startswith(p + "/") for p in paths)]
def text(path, change): return lambda f: f.__setitem__(path, change(f[path]))
def new(path, words): return lambda f: f.__setitem__(path, words)
def both(*changes): return lambda f: [c(f) for c in changes]


F, T = ["-a", "Finder", "{office}"], lambda n: ["-a", "TextEdit", "{office}/" + n]
W = lambda p: ["-a", "Safari", "{site}/" + p]
# Files
task("files", 'In the folder Projects make a new folder called 2027 and move every file whose name begins with 2027 into it.', F, files=both(make("Projects/2027"), move(*((f"Projects/{n}", f"Projects/2027/{n}") for n in ("2027 plan.txt", "2027 budget.csv", "2027 staff.txt")))))
task("files", 'Rename the file ideas.txt in the folder Projects to "Ideas for Alpenglas.txt".', F, files=move(("Projects/ideas.txt", "Projects/Ideas for Alpenglas.txt")))
task("files", 'Move every file that ends in .tmp in the folder "Downloads here" to the Trash. Leave the rest.', F, files=drop("Downloads here/setup.tmp", "Downloads here/cache.tmp", "Downloads here/a.tmp"))
task("files", 'Put a copy of expenses.txt into the folder Archive. The original stays where it is.', F, files=lambda f: f.__setitem__("Archive/expenses.txt", f["expenses.txt"]))
task("files", 'In the folder Drafts keep only the newest version of the offer, v3, and call it offer.txt. Move the other two to the Trash.', F, files=both(drop("Drafts/offer v1.txt", "Drafts/offer v2.txt"), move(("Drafts/offer v3.txt", "Drafts/offer.txt"))))
task("files", 'In the folder Invoices make one folder for each customer, Alpenglas, Bauer and Porto, and put their invoices into them.', F, files=both(make("Invoices/Alpenglas", "Invoices/Bauer", "Invoices/Porto"), move(*((f"Invoices/{n}", f"Invoices/{n.split()[0]}/{n}") for n in FOLDERS["Invoices"]))))
task("files", 'Move the folder Old, with all that is in it, into the folder Archive.', F, files=move(("Old", "Archive/Old")))
task("files", 'Rename the three pictures in the folder Photos to "Lisbon 1.png", "Lisbon 2.png" and "Lisbon 3.png", in the order of their numbers.', F, files=move(*((f"Photos/IMG_{i}.png", f"Photos/Lisbon {i}.png") for i in (1, 2, 3))))
task("files", 'Two folders here are empty. Move both to the Trash.', F, files=drop("Empty A", "Empty B"))
task("files", 'Give the file minutes.txt the red tag.', F, files=lambda f: None, also=lambda root: [] if "Red" in tags(office(root) / "minutes.txt") else ["minutes.txt has no red tag"], solve=lambda root: set_tag(office(root) / "minutes.txt"))
# Text
task("text", "In the open document, replace every Tuesday by Thursday, and save it.", T("notes.txt"), files=text("notes.txt", lambda t: t.replace("Tuesday", "Thursday")))
task("text", 'Add a last line to the open document: "Friday: call Ines". Then save it.', T("notes.txt"), files=text("notes.txt", lambda t: t + "Friday: call Ines\n"))
task("text", "Put the lines of the open list into alphabetical order and save it.", T("shopping.txt"), files=text("shopping.txt", lambda t: "\n".join(sorted(t.split())) + "\n"))
task("text", "Delete the second paragraph of the open speech, the one about being too long. Keep the other two, and save it.", T("speech.txt"), files=text("speech.txt", lambda t: "Welcome to all of you.\n\nThank you for coming.\n"))
task("text", "Fill in the open letter: the name is Mara Lindt and the date is 3 January. Save it.", T("letter.txt"), files=text("letter.txt", lambda t: t.replace("[name]", "Mara Lindt").replace("[date]", "3 January")))
task("text", "The year is wrong in both places of the open minutes. It has to be 2027. Correct it and save.", T("minutes.txt"), files=text("minutes.txt", lambda t: t.replace("2026", "2027")))
task("text", 'Make the title "Packing list" in the open document bold, only the title, and save it.', T("list.rtf"), files=lambda f: f.pop("list.rtf"), also=lambda root: bold_problems(office(root) / "list.rtf"), solve=lambda root: (office(root) / "list.rtf").write_text(RTF.replace("Packing list", r"\b Packing list\b0")))
task("text", 'Write a new text file called todo.txt in the folder Office with these three lines: "Pay the rent", "Water the plants", "Call Tom".', F, files=new("todo.txt", "Pay the rent\nWater the plants\nCall Tom\n"))
# Pages
task("web", "Add a new contact: Lea Winter, Winter Boats, lea@winterboats.example, +49 40 555 77, Hamburg.", W("contacts"), posts=[dict(form="contacts", Name="Lea Winter", Company="Winter Boats", Email="lea@winterboats.example", Phone="+49 40 555 77", City="Hamburg")])
task("web", "Ines Bauer has a new phone number: +49 89 555 99. Change it in the contacts.", W("contacts"), posts=[dict(form="edit", who="Ines Bauer", Name="Ines Bauer", Company="Bauer & Sohn", Phone="+49 89 555 99", City="Munich")])
task("web", "Order two Arc Mini and one Halo. They go to Ruth Okafor, Harbour Road 12, Porto, by express.", W("shop"), posts=[dict(form="add", lamp="Arc Mini", Number="2"), dict(form="add", lamp="Halo", Number="1"), dict(form="order", Name="Ruth Okafor", Street="Harbour Road 12", City="Porto", Delivery="Express")])
task("web", "Put the cheapest lamp of the shop into the basket, once. Do not order.", W("shop"), posts=[dict(form="add", lamp="Coil", Number="1")])
task("web", "Book the first free appointment on Friday for Tom Reed, phone +44 161 555 06.", W("book"), posts=[dict(form="booking", slot="Friday 15:00", Name="Tom Reed", Phone="+44 161 555 06", Note="")])
task("web", "Archive both mails from Northwind.", W("mail"), posts=[dict(form="archive", mail="1"), dict(form="archive", mail="3")])
task("web", "Delete the mail that is an advertisement.", W("mail"), posts=[dict(form="delete", mail="5")])
task("web", "I do not want mails about offers any more, and I want to see prices with tax. Save it.", W("settings"), posts=[{"form": "settings", "Email me about orders": "on", "Show prices with tax": "on", "Remember this device": "on"}])
task("web", "Enter my hours: 8 from Monday to Wednesday, 6 on Thursday and 4 on Friday. Save them.", W("hours"), posts=[dict(form="hours", Mon="8", Tue="8", Wed="8", Thu="6", Fri="4")])
task("web", "How many lamps were sold in all four regions together last quarter?", W("report"), posts=[], answer=[r"1,?506"])
# Across two apps
task("cross", "The text file card.txt in the folder Office holds a business card. Add that person to the contacts on the page that is open in Safari.", W("contacts"), posts=[dict(form="contacts", Name="Lea Winter", Company="Winter Boats", Email="lea@winterboats.example", Phone="+49 40 555 77", City="Hamburg")])
task("cross", 'Look at the report in Safari. Write the region that brought in the most euros, only its name, into a new text file best.txt in the folder Office.', W("report"), files=new("best.txt", "South\n"))
task("cross", 'Add up the amounts in expenses.txt in the folder Office and add a last line to that file: "Total" and the sum, such as "Total 12.50". Save it.', F, files=text("expenses.txt", lambda t: t + "Total 303.50\n"))
task("cross", "Dana Fox proposes a time in her mail. Book exactly that appointment for her, with her phone number.", W("mail"), posts=[dict(form="booking", slot="Thursday 14:30", Name="Dana Fox", Phone="+44 20 555 05", Note="")])
task("cross", "Joao Reis asks in a mail how many lamps we sold in the North last quarter. The report knows. Answer his mail with one short sentence that holds the number, and send it.", W("mail"), posts=[dict(form="reply", mail="2", Text=re.compile(r"\b412\b"))])
task("cross", 'Write the names of the pictures in the folder Photos into a new text file photos.txt in the folder Office, one in each line.', F, files=new("photos.txt", "IMG_1.png\nIMG_2.png\nIMG_3.png\n"))
task("cross", "My hours of this week are in the file hours.txt in the folder Office. Enter them on the page that is open in Safari and save them.", W("hours"), posts=[dict(form="hours", Mon="8", Tue="7.5", Wed="8", Thu="6", Fri="4")])
task("cross", 'Mara Lindt has written that she has a new address. Write it into a new text file mara.txt in the folder Office: her name in the first line, the street in the second, the postcode and city in the third.', W("mail"), files=new("mara.txt", "Mara Lindt\nLindenweg 4\n8010 Graz\n"))
task("cross", "Add the phone number of Jonas Bauer from the contacts in Safari as a last line to notes.txt in the folder Office, only the number, and save it.", W("contacts"), files=text("notes.txt", lambda t: t + "+49 89 555 03\n"))
task("cross", "When is the invoice of Ines Bauer due, and is there a folder for invoices in the folder Office?", W("mail"), posts=[], answer=[r"15(th)?( of)? January|January 15", r"(?i)\byes\b|there is|Invoices"])
task("cross", 'Make a new folder "Thursday" in the folder Office and move minutes.txt and hours.txt into it. Then book the free appointment on Thursday at 11:00 for Ruth Okafor, with "minutes" as the note.', F, files=both(make("Thursday"), move(("minutes.txt", "Thursday/minutes.txt"), ("hours.txt", "Thursday/hours.txt"))), posts=[dict(form="booking", slot="Thursday 11:00", Name="Ruth Okafor", Phone="", Note="minutes")])
task("cross", "What would two Halo and one Dome cost together? The shop is open in Safari. Write only the number into a new text file price.txt in the folder Office.", W("shop"), files=new("price.txt", "560\n"))


def tags(path):
    r = subprocess.run(["/usr/bin/xattr", "-px", "com.apple.metadata:_kMDItemUserTags", str(path)], capture_output=True, text=True)
    return [t.split("\n")[0] for t in plistlib.loads(bytes.fromhex("".join(r.stdout.split())))] if r.returncode == 0 else []
def set_tag(path): subprocess.run(["/usr/bin/xattr", "-wx", "com.apple.metadata:_kMDItemUserTags", plistlib.dumps(["Red\n6"], fmt=plistlib.FMT_BINARY).hex(), str(path)], check=True)
def bold_problems(path):
    # macOS turns it into HTML, which says what is bold however TextEdit wrote it.
    shown = subprocess.run(["/usr/bin/textutil", "-convert", "html", "-stdout", str(path)], capture_output=True, text=True).stdout if path.exists() else ""
    style = {m[0]: "bold" in m[1].lower() for m in re.findall(r"(?:p|span)\.(\w+) \{([^}]*)\}", shown)}
    bold = [re.sub(r"<[^>]+>", "", m[1]).strip() for m in re.findall(r"<b>()(.*?)</b>", shown, re.S)] + [re.sub(r"<[^>]+>", "", t).strip() for c, t in re.findall(r'<p class="(\w+)">(.*?)</p>', shown, re.S) if style.get(c)]
    plain = re.sub(r"\s+", " ", re.sub(r"<style.*?</style>|<[^>]+>", " ", shown, flags=re.S))
    return ([] if [b for b in bold if b] and all(b == "Packing list" for b in bold if b) else [f"bold is {bold}"]) + ([] if "Tent for three" in plain and "Rope, 20 m" in plain else ["the list has lost something"])


GOOD = "1506, on 15 January, and yes, there is a folder Invoices"  # an answer that satisfies every task with one


def same_text(a, b): return [l.rstrip() for l in a.strip().splitlines()] == [l.rstrip() for l in b.strip().splitlines()]


def check(t, root, answer=""):
    want, have, problems = start_files(), everything(root), []
    if t["files"]: t["files"](want)
    for path in sorted(want.keys() | have.keys()):
        if path == "list.rtf" and t["also"]: continue
        if path not in have: problems.append(f"missing: {path}")
        elif path not in want: problems.append(f"should not be there: {path}")
        elif not same_text(want[path], have[path]): problems.append(f"{path} says {have[path][:120]!r}")
    left = sent(root)
    for post in t["posts"] or []:
        hit = next((s for s in left if s.keys() == post.keys() and all(v.search(s[k]) if isinstance(v, re.Pattern) else s[k].strip() == v for k, v in post.items())), None)
        if hit: left.remove(hit)
        else: problems.append(f"never sent: { {k: v if isinstance(v, str) else v.pattern for k, v in post.items()} }")
    problems += [f"sent as well: {s}" for s in left]
    problems += [f"the answer lacks {p}: {answer[:200]!r}" for p in t["answer"] or [] if not re.search(p, answer)]
    return problems + (t["also"](root) if t["also"] else [])


def solve(t, root, port):
    if t["files"]:
        want = start_files(); t["files"](want); keep = (office(root) / "list.rtf").read_text(); shutil.rmtree(office(root)); office(root).mkdir()
        for path, words in sorted(want.items()):
            p = office(root) / path
            p.mkdir(parents=True, exist_ok=True) if words == "folder" else p.write_text(words)
        if "list.rtf" not in want: (office(root) / "list.rtf").write_text(keep)
    if t["solve"]: t["solve"](root)
    for post in t["posts"] or []:
        data = {k: v if isinstance(v, str) else "It was 412." for k, v in post.items() if k != "form"}
        urllib.request.urlopen(f"http://127.0.0.1:{port}/{post['form']}", urllib.parse.urlencode(data).encode()).read()


if __name__ == "__main__":
    what, by_id = sys.argv[1], {t["id"]: t for t in TASKS}
    if what == "list": print(json.dumps([{k: t[k] for k in ("id", "kind", "ask", "open")} for t in TASKS], ensure_ascii=False, indent=1))
    elif what == "serve": http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), Handler).serve_forever()
    elif what == "prepare": prepare(sys.argv[3])
    elif what == "check": print("\n".join(check(by_id[sys.argv[2]], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else "") + ["checked"]))
    elif what == "solve": solve(by_id[sys.argv[2]], sys.argv[3], sys.argv[4])
    elif what == "selftest":
        root, port, bad = sys.argv[2], sys.argv[3], 0
        here = [t for t in TASKS if sys.platform == "darwin" or not t["also"]]
        if len(here) < len(TASKS): print("not a Mac, left out:", *(t["id"] for t in TASKS if t not in here))
        for t in here:
            prepare(root); before = check(t, root)
            solve(t, root, port); after = check(t, root, GOOD)
            (office(root) / "Archive" / "2024.txt").write_text("spoiled"); spoiled = check(t, root, GOOD)
            (office(root) / "Archive" / "2024.txt").write_text("content of 2024.txt\n"); urllib.request.urlopen(f"http://127.0.0.1:{port}/delete", b"mail=7").read(); extra = check(t, root, GOOD)
            if not before or after or not spoiled or not extra: bad += 1; print("BAD", t["id"], "accepts the start" * (not before), "accepts a spoiled file" * (not spoiled), "accepts a mail deleted as well" * (not extra), after)
        print(len(here), "tasks tested,", bad, "bad"); sys.exit(bad > 0)
