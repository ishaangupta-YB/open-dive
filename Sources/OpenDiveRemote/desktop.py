"""Runs inside the sandbox and drives one Chromium window through accessibility and X11 input.

One request does what would take a dozen calls to Daytona's own API, each a 70 ms round trip. The
target is re-checked here, just before posting, so nothing can change in between unnoticed.
"""
import base64, ctypes, http.server, json, os, select, shutil, socket, struct, subprocess, sys, threading, time

import gi
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GdkPixbuf, Gio


class Refused(Exception):
    """`kind` is what the Swift side turns into a DriverError."""
    def __init__(self, kind, message=""):
        super().__init__(message)
        self.kind = kind


# MARK: Accessibility

ACCESSIBLE, PROPERTIES = "org.a11y.atspi.Accessible", "org.freedesktop.DBus.Properties"
COMPONENT, TEXT, VALUE = "org.a11y.atspi.Component", "org.a11y.atspi.Text", "org.a11y.atspi.Value"
ROOT = "/org/a11y/atspi/accessible/root"


def pad(b, n): return b + b"\0" * (-len(b) % n)
def marshal(s): s = s.encode(); return struct.pack("<I", len(s)) + s + b"\0"
def string(b, at=0): n, = struct.unpack_from("<I", b, at); return b[at + 4:at + 4 + n].decode("utf-8", "replace")


class Bus:
    """Just enough D-Bus to send hundreds of small calls in one go. Through Gio the same tree takes five times longer."""

    def __init__(self, address):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(3)
        self.sock.connect(address.split("path=")[1].split(",")[0])
        self.sock.sendall(b"\0AUTH EXTERNAL " + str(os.getuid()).encode().hex().encode() + b"\r\nBEGIN\r\n")
        while self.sock.recv(1) != b"\n": pass
        self.serial, self.rest, self.heads, self.lock = 0, b"", {}, threading.Lock()

    def _message(self, path, interface, member, signature="", body=b""):
        self.serial += 1
        key = (interface, member, signature)
        if key not in self.heads:
            f = pad(b"\2\1s\0" + marshal(interface), 8) + b"\3\1s\0" + marshal(member)
            if signature: f = pad(f, 8) + b"\x08\1g\0" + bytes([len(signature)]) + signature.encode() + b"\0"
            self.heads[key] = f
        fields = pad(b"\1\1o\0" + marshal(path), 8) + self.heads[key]
        return struct.pack("<cBBBIII", b"l", 1, 0, 1, len(body), self.serial, len(fields)) + pad(fields, 8) + body

    def send(self, *call):
        """Sends without waiting for the answer. On a connection of its own, or a slow read would hold it up."""
        if select.select([self.sock], [], [], 0)[0]: self.sock.recv(1 << 20)  # earlier answers, which nobody needs
        self.sock.sendall(self._message(*call))

    def calls(self, calls):
        """Answers in order. None where the element is gone or does not support the call."""
        with self.lock:
            first, out, left = self.serial + 1, [None] * len(calls), len(calls)
            self.sock.sendall(b"".join(self._message(*c) for c in calls))
            buf, at = self.rest, 0
            while left:
                while True:
                    if len(buf) - at >= 16:
                        size, _, fields = struct.unpack_from("<III", buf, at + 4)
                        start = 16 + (fields + 7 & ~7)
                        if len(buf) - at >= start + size: break
                    more = self.sock.recv(1 << 20)
                    if not more: raise ConnectionError("the browser closed its accessibility connection")
                    buf, at = buf[at:] + more, 0
                if buf[at + 1] in (2, 3):
                    i = self._reply_to(buf, at + 16, at + 16 + fields) - first
                    if 0 <= i < len(out):
                        if buf[at + 1] == 2: out[i] = buf[at + start:at + start + size]
                        left -= 1
                at += start + size
            self.rest = buf[at:]
            return out

    @staticmethod
    def _reply_to(buf, p, end):
        base = p - 16
        while p < end:
            code, kind = buf[p], buf[p + 2:p + 3]
            if code == 5: return struct.unpack_from("<I", buf, p + 4)[0]
            p += 6 + buf[p + 4] if kind == b"g" else 8 if kind == b"u" else 9 + struct.unpack_from("<I", buf, p + 4)[0]
            p = base + (p - base + 7 & ~7)
        return -1


def references(b):
    """Decodes an array of (bus name, path) and returns the paths."""
    end, p, out = 8 + struct.unpack_from("<I", b)[0], 8, []
    while p < end:
        p = p + 7 & ~7
        p = p + 5 + struct.unpack_from("<I", b, p)[0] + 3 & ~3
        size, = struct.unpack_from("<I", b, p)
        out.append(b[p + 4:p + 4 + size].decode())
        p += size + 5
    return out


def dictionary(b):
    end, p, out = 8 + struct.unpack_from("<I", b)[0], 8, {}
    while p < end:
        p = p + 7 & ~7
        key = string(b, p); p = p + 5 + struct.unpack_from("<I", b, p)[0] + 3 & ~3
        out[key] = string(b, p); p += 5 + struct.unpack_from("<I", b, p)[0]
    return out


# AT-SPI role numbers to the names macOS uses, so prompts and policy see the same thing on both.
ROLES = {
    7: "CheckBox", 8: "MenuItem", 11: "PopUpButton", 16: "Group", 23: "Window", 27: "Image", 31: "List", 32: "Row", 33: "Menu",
    34: "MenuBar", 35: "MenuItem", 37: "RadioButton", 38: "TabGroup", 40: "TextField", 42: "ProgressIndicator", 43: "Button",
    44: "RadioButton", 45: "MenuItem", 51: "Slider", 52: "Incrementor", 55: "Table", 56: "Cell", 57: "Cell", 58: "Cell", 61: "TextField",
    62: "CheckBox", 79: "TextField", 83: "Heading", 88: "Link", 90: "Row", 98: "List", 99: "Group", 110: "Group", 116: "StaticText", 129: "PopUpButton",
}
SUBROLES = {16: "ApplicationDialog", 37: "TabButton", 40: "SecureTextField", 62: "Toggle"}
CONTROLS = {"CheckBox", "MenuItem", "PopUpButton", "RadioButton", "TextField", "TextArea", "Button", "Slider", "Incrementor", "Link"}
PRESSABLE = {"CheckBox", "MenuItem", "PopUpButton", "RadioButton", "Button", "Link"}
CHECKED, ENABLED, EXPANDED, FOCUSED, MULTILINE, SELECTED, SHOWING = 1 << 4, 1 << 8, 1 << 10, 1 << 12, 1 << 17, 1 << 23, 1 << 25


class Element:
    __slots__ = ("path", "role", "subrole", "label", "value", "frame", "state", "parent", "hints", "more")

    @property
    def secure(self): return self.subrole == "SecureTextField"


class Browser:
    def __init__(self):
        self.bus = self.effects = self.pid = None
        self.partial = False  # whether the last scan missed something
        self.document = self.known = None  # the page of the last scan, and the last page that was read completely

    def connect(self):
        """Chromium registers with the accessibility bus a moment after it starts."""
        session = Gio.bus_get_sync(Gio.BusType.SESSION)
        address = session.call_sync("org.a11y.Bus", "/org/a11y/bus", "org.a11y.Bus", "GetAddress", None, None, 0, 2000, None).unpack()[0]
        flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
        shared = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)
        def ask(name, path, interface, member, args=None): return shared.call_sync(name, path, interface, member, args, None, 0, 2000, None).unpack()
        for name, path in ask("org.a11y.atspi.Registry", ROOT, ACCESSIBLE, "GetChildren")[0]:
            pid = ask("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID", gi.repository.GLib.Variant("(s)", (name,)))[0]
            if "chromium" in open(f"/proc/{pid}/cmdline").read():
                private = ask(name, ROOT, "org.a11y.atspi.Application", "GetApplicationBusAddress")[0]
                self.bus, self.effects, self.pid = Bus(private), Bus(private), pid
                shared.close_sync(None)
                return
        raise ConnectionError("the browser is not on the accessibility bus yet")

    def scan(self):
        """Everything showing, in document order: (title, address, elements)."""
        name = pad(marshal(ACCESSIBLE), 4) + marshal("Name")
        info, children, level, title, document, listed, cut = {}, {}, [ROOT], "", None, set(), []
        self.partial = False
        while level:
            states = self.bus.calls([(p, ACCESSIBLE, "GetState") for p in level])
            self.partial |= None in states
            states = {p: struct.unpack_from("<I", s, 4)[0] for p, s in zip(level, states) if s}
            shown = [p for p in level if states.get(p, 0) & SHOWING or p == ROOT or p in listed]
            cut += self._cut(children, info, set(level), set(shown))
            level = shown
            r = self.bus.calls([c for p in level for c in (
                (p, ACCESSIBLE, "GetChildren"), (p, ACCESSIBLE, "GetRole"), (p, PROPERTIES, "Get", "ss", name),
                (p, COMPONENT, "GetExtents", "u", b"\0\0\0\0"))])
            below = []
            for i, p in enumerate(level):
                kids, role, label, box = r[4 * i:4 * i + 4]
                if not (kids and role and label and box):
                    self.partial = True
                    continue
                role, box = struct.unpack("<I", role)[0], struct.unpack("<iiii", box)
                label = " ".join(string(label, 4).split())
                if role == 95 and not document: title, document = label, p
                info[p] = (role, label, box, states.get(p, 0))
                children[p] = references(kids)
                below += children[p]
                if role == 33: listed.update(children[p])  # an open menu may be longer than the screen, and macOS lists all of it
            level = below
        elements = self._collect(info, children)
        self._mark(cut, children, elements)
        self.document = document
        self._details(elements)
        address = self.bus.calls([(document, "org.a11y.atspi.Document", "GetAttributeValue", "s", marshal("URI"))])[0] if document else None
        address = address and string(address)
        self.partial |= not elements or not address  # a page has no address until it has loaded
        return title, address, elements

    def _cut(self, children, info, level, shown):
        """(parent, more above, more below) for boxes of which only some children can be seen, because of scrolling."""
        found, asked = [], []
        for parent, kids in children.items():
            if not kids or kids[0] not in level or info[parent][0] in (33, 11): continue
            seen = [i for i, k in enumerate(kids) if k in shown]
            if not seen or len(seen) == len(kids): continue
            for edge, i in (("above", seen[0] - 1), ("below", seen[-1] + 1)):
                if 0 <= i < len(kids): found.append((parent, edge)); asked += [kids[i], kids[seen[0] if edge == "above" else seen[-1]]]
        boxes = self.bus.calls([(p, COMPONENT, "GetExtents", "u", b"\0\0\0\0") for p in asked])
        for (parent, edge), hidden, near in zip(found, boxes[::2], boxes[1::2]):
            if not hidden or not near: continue
            (_, y, w, h), (_, top, wide, tall) = struct.unpack("<iiii", hidden), struct.unpack("<iiii", near)
            # Something without a size, or beside its neighbour, is hidden for another reason.
            if min(w, h, wide, tall) > 0 and (y + h <= top + 1 if edge == "above" else y >= top + tall - 1): yield parent, edge

    @staticmethod
    def _mark(cut, children, elements):
        number = {e.path: i for i, e in enumerate(elements)}
        for e in elements: e.more = set()
        for parent, edge in cut:
            inside, stack = [], [parent]
            while stack:
                p = stack.pop()
                if p in number: inside.append(number[p])
                stack += children.get(p, [])
            inside = [i for i in inside if elements[i].path != parent] or inside
            if inside: elements[min(inside) if edge == "above" else max(inside)].more.add(edge)

    def read(self):
        """A scan that is whole, if that is possible within half a second. A page that is loading fills in bit by bit and
        does not say so, so a new page counts as whole once two readings agree."""
        deadline, last = time.time() + 0.5, None
        while True:
            seen = self.scan()
            size = (self.document, len(seen[2]))
            if not self.partial and (self.document == self.known or size == last):
                self.known = self.document
                return seen
            if time.time() > deadline:
                self.partial = True
                return seen
            last = size
            time.sleep(0.1)

    @staticmethod
    def _collect(info, children):
        out, stack = [], [(ROOT, None)]
        while stack:
            path, parent = stack.pop()
            if path not in info: continue
            number, label, box, state = info[path]
            role, me = ROLES.get(number, ""), parent
            if role == "TextField" and number != 40 and state & MULTILINE: role = "TextArea"
            above = out[parent].label if parent is not None else ""
            repeated = role == "StaticText" and label in above
            if role in CONTROLS or label and role and role != "Window" and not repeated:
                e = Element()
                e.path, e.role, e.subrole, e.label, e.value, e.state, e.parent, e.hints = path, role, SUBROLES.get(number, ""), label, None, state, parent, []
                e.frame = box if box[2] > 0 and box[3] > 0 else None
                me = len(out)
                out.append(e)
            stack += [(c, me) for c in reversed(children[path])]
        return Browser._without_echoes(out)

    @staticmethod
    def _without_echoes(elements):
        """Drops the visible caption of a control and the cell around it, which repeat the control's own name."""
        drop = set()
        for i, e in enumerate(elements):
            if e.role not in CONTROLS or not e.label: continue
            for j in (i - 1, i + 1):
                if 0 <= j < len(elements) and elements[j].role == "StaticText" and elements[j].label == e.label: drop.add(j)
            if e.parent is not None and elements[e.parent].role == "Cell" and elements[e.parent].label == e.label: drop.add(e.parent)
        new, out = {None: None}, []
        for i, e in enumerate(elements):
            if i in drop: new[i] = new[e.parent]; continue
            e.parent = new[e.parent]
            new[i] = len(out)
            out.append(e)
        return out

    def _details(self, elements):
        """Values, and the developer's names for controls. A password's value is never asked for."""
        value = pad(marshal(VALUE), 4) + marshal("CurrentValue")
        asked, calls, popups = [], [], []
        for e in elements:
            if e.role in ("CheckBox", "RadioButton"):
                e.value = "1" if e.state & (SELECTED if e.subrole == "TabButton" else CHECKED) else "0"
            elif e.role in ("Slider", "Incrementor"):
                asked.append((e, "number")); calls.append((e.path, PROPERTIES, "Get", "ss", value))
            elif e.role == "PopUpButton": popups.append(e)
            elif e.role in ("TextField", "TextArea") and not e.secure:
                asked.append((e, "text")); calls.append((e.path, TEXT, "GetText", "ii", struct.pack("<ii", 0, -1)))
            if e.role in CONTROLS:
                asked.append((e, "attributes")); calls.append((e.path, ACCESSIBLE, "GetAttributes"))
        for (e, what), r in zip(asked, self.bus.calls(calls)):
            if not r: continue
            if what == "text": e.value = string(r)
            elif what == "number": e.value = f"{struct.unpack_from('<d', r, 8)[0]:g}"
            else:
                a = dictionary(r)
                e.hints = [a[k] for k in ("id", "description") if a.get(k)]
        # What a popup button shows is the name of the selected entry of its closed menu.
        for popup in popups:
            menu = references(self.bus.calls([(popup.path, ACCESSIBLE, "GetChildren")])[0] or bytes(8))
            chosen = menu and self.bus.calls([(menu[0], "org.a11y.atspi.Selection", "GetSelectedChild", "i", bytes(4))])[0]
            if chosen:
                path = string(chosen, 4 + struct.unpack_from("<I", chosen)[0] + 4 & ~3)
                name = self.bus.calls([(path, PROPERTIES, "Get", "ss", pad(marshal(ACCESSIBLE), 4) + marshal("Name"))])[0]
                popup.value = name and string(name, 4)


# MARK: Input

x11, xtst = ctypes.CDLL("libX11.so.6"), ctypes.CDLL("libXtst.so.6")
x11.XOpenDisplay.restype = ctypes.c_void_p
x11.XkbKeycodeToKeysym.restype = x11.XStringToKeysym.restype = ctypes.c_ulong
x11.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
x11.XKeysymToKeycode.restype = ctypes.c_ubyte
x11.XChangeKeyboardMapping.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_ulong), ctypes.c_int]
KEYS = {"enter": "Return", "tab": "Tab", "space": "space", "delete": "BackSpace", "forward_delete": "Delete", "escape": "Escape",
        "up": "Up", "down": "Down", "left": "Left", "right": "Right", "home": "Home", "end": "End", "page_up": "Prior", "page_down": "Next",
        "shift": "Shift_L", "control": "Control_L", "option": "Alt_L"}


class Input:
    """The only thing that posts events. Posting and releasing share one lock, so once a release has raised
    the round, nothing from an earlier one gets out."""

    def __init__(self):
        self.display = ctypes.c_void_p(x11.XOpenDisplay(None))
        self.lock, self.round, self.keys, self.buttons, self.extra = threading.Lock(), 0, [], [], {}
        self.mine = threading.local()  # .acted: whether this request has already done something that counts
        self.spare = [c for c in range(9, 255) if not any(x11.XkbKeycodeToKeysym(self.display, c, 0, n) for n in (0, 1))]

    def release(self, round):
        with self.lock:
            self.round = max(self.round, round)
            for b in self.buttons: xtst.XTestFakeButtonEvent(self.display, b, 0, 0)
            for k in reversed(self.keys): xtst.XTestFakeKeyEvent(self.display, k, 0, 0)
            self.buttons, self.keys = [], []
            x11.XFlush(self.display)

    def post(self, round, event, acts=True):
        """`event` runs only while its round is still open. Pointing and focusing do not count as acting."""
        with self.lock:
            if round != self.round: raise Refused("cancelled")
            event()
            self.mine.acted = self.mine.acted or acts
            x11.XFlush(self.display)

    def move(self, round, p): self.post(round, lambda: xtst.XTestFakeMotionEvent(self.display, -1, round_(p[0]), round_(p[1]), 0), acts=False)

    def button(self, round, n, down):
        def event():
            xtst.XTestFakeButtonEvent(self.display, n, down, 0)
            self.buttons.append(n) if down else self.buttons.remove(n)
        self.post(round, event)

    def key(self, round, code, down):
        def event():
            xtst.XTestFakeKeyEvent(self.display, code, down, 0)
            self.keys.append(code) if down else self.keys.remove(code)
        self.post(round, event)

    def tap(self, round, code):
        self.key(round, code, 1)
        self.key(round, code, 0)

    def code(self, name):
        """(key code, needs shift) for a key name or a character."""
        symbol = x11.XStringToKeysym(KEYS.get(name, name.upper()).encode()) if len(name) > 1 else symbol_for(name)
        if symbol in self.extra: return self.extra[symbol], False
        code = x11.XKeysymToKeycode(self.display, symbol)
        for level in (0, 1):
            if code and x11.XkbKeycodeToKeysym(self.display, code, 0, level) == symbol: return code, level == 1
        raise Refused("unsupported", f"no key for {name}")

    def prepare(self, text):
        """Gives characters the layout lacks a key of their own. All at once, because apps need a moment to notice."""
        missing = []
        for c in dict.fromkeys(text):
            try: self.code(c)
            except Refused: missing.append(symbol_for(c))
        if len(missing) > len(self.spare): raise Refused("unsupported", "too many different characters")
        if len(missing) > len(self.spare) - len(self.extra): self.extra = {}
        free = [c for c in self.spare if c not in self.extra.values()]
        for symbol, code in zip(missing, free):
            x11.XChangeKeyboardMapping(self.display, code, 2, (ctypes.c_ulong * 2)(symbol, symbol), 1)
            self.extra[symbol] = code
        if missing:
            x11.XSync(self.display, 0)
            time.sleep(0.05)


def round_(v): return int(v + 0.5)
def symbol_for(c):
    if c in "\n\r": return 0xFF0D
    if c == "\t": return 0xFF09
    return ord(c) if 0x20 <= ord(c) <= 0xFF else 0x1000000 | ord(c)


# MARK: Desktop

class Desktop:
    def __init__(self):
        self.browser, self.input, self.process = Browser(), Input(), None
        self.generation, self.seen = 0, {}
        self.look = threading.Lock()
        screen = Gdk.get_default_root_window()
        self.size = (screen.get_width(), screen.get_height())

    def open(self, url):
        with self.look:
            if self.process: self.process.kill(); self.process.wait()
            shutil.rmtree("/tmp/opendive-profile", ignore_errors=True)
            os.makedirs("/tmp/opendive-profile/Default")
            with open("/tmp/opendive-profile/Default/Preferences", "w") as f:
                json.dump({"credentials_enable_service": False}, f)  # or it offers to save every password it sees
            # The container has no user namespaces for Chromium's own sandbox. Only our fixture page is ever loaded.
            self.process = subprocess.Popen(
                ["chromium", "--kiosk", f"--app={url}", "--force-renderer-accessibility", "--no-sandbox", "--test-type", "--no-first-run",
                 "--password-store=basic", "--disable-features=Translate", "--disable-gpu",
                 "--user-data-dir=/tmp/opendive-profile"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            deadline = time.time() + 20
            while True:
                try:
                    self.browser.connect()
                    if self.browser.scan()[2]: return {}
                except Exception:
                    if time.time() > deadline: raise
                if time.time() > deadline: raise TimeoutError("the page never appeared")
                time.sleep(0.1)

    def attach(self):
        """Drives the browser somebody else has opened. Its own bar and tabs are on the screen then, as on a Mac."""
        with self.look:
            deadline = time.time() + 20
            while True:
                try:
                    self.browser.connect()
                    if self.browser.scan()[2]: return {"size": self.size}
                except Exception:
                    if time.time() > deadline: raise
                if time.time() > deadline: raise TimeoutError("the page never appeared")
                time.sleep(0.1)

    def observe(self, image=None):
        with self.look:
            t0 = time.time()
            title, address, elements = self.browser.read()
            partial = self.browser.partial
            t1 = time.time()
            secure = [e.frame for e in elements if e.secure]
            pixels = self._capture(secure)
            if secure and [e.frame for e in self.browser.scan()[2] if e.secure] != secure: pixels = None  # it moved meanwhile
            t2 = time.time()
            self.generation += 1
            mine = self.generation
            self.seen[mine] = (title, elements)
            self.seen.pop(mine - 16, None)
        out = {"generation": mine, "title": title, "url": address, "size": self.size, "partial": partial, "pid": self.browser.pid, "elements": [
            {"role": e.role, "subrole": e.subrole, "label": e.label, "value": e.value, "frame": e.frame, "parent": e.parent, "hints": e.hints,
             "enabled": bool(e.state & ENABLED), "focused": bool(e.state & FOCUSED), "secure": e.secure,
             "selected": bool(e.state & SELECTED), "more": sorted(e.more)} for e in elements]}
        if pixels:
            out["fingerprint"] = self._fingerprint(pixels, elements)
            if image:
                if tuple(image) != self.size: pixels = pixels.scale_simple(image[0], image[1], GdkPixbuf.InterpType.BILINEAR)
                out["image"] = base64.b64encode(pixels.save_to_bufferv("jpeg", ["quality"], ["80"])[1]).decode()
        out["ms"] = {"tree": (t1 - t0) * 1000, "capture": (t2 - t1) * 1000, "encode": (time.time() - t2) * 1000}
        return out

    def _capture(self, secure):
        pixels = Gdk.pixbuf_get_from_window(Gdk.get_default_root_window(), 0, 0, *self.size)
        for frame in secure:
            if frame is None: return None
            self._fill(pixels, frame)
        return pixels

    def _fill(self, pixels, frame):
        x0, y0 = max(0, frame[0] - 2), max(0, frame[1] - 2)
        x1, y1 = min(self.size[0], frame[0] + frame[2] + 2), min(self.size[1], frame[1] + frame[3] + 2)
        if x1 > x0 and y1 > y0: pixels.new_subpixbuf(x0, y0, x1 - x0, y1 - y0).fill(0x000000FF)

    def _fingerprint(self, pixels, elements):
        """Mean brightness on a grid. The focused text field is left out: its caret blinks, and accessibility reports its text."""
        small = pixels.copy()
        for e in elements:
            if e.state & FOCUSED and e.role in ("TextField", "TextArea") and e.frame: self._fill(small, e.frame)
        small = small.scale_simple(64, 48, GdkPixbuf.InterpType.BILINEAR)
        data, stride, n = small.get_pixels(), small.get_rowstride(), small.get_n_channels()
        return [sum(data[y * stride + x * n:y * stride + x * n + 3]) // 3 for y in range(48) for x in range(64)]

    # MARK: Acting

    def perform(self, round, generation, action, target=None, to=None, focus=None, **a):
        if generation not in self.seen: raise Refused("stale")
        if round > self.input.round: self.input.release(round)  # that release never arrived
        self.input.mine.acted = False
        self.input.post(round, lambda: None, acts=False)
        title, before = self.seen[generation]
        with self.look: now_title, _, now = self.browser.scan()
        if title != now_title: raise Refused("changed", "another page is in front")

        here = {e.path: e for e in now}
        def later(i):
            """The element with this number in the snapshot, as it is now."""
            if not 0 <= i < len(before): raise Refused("stale")
            return here.get(before[i].path)

        def find(t):
            """The element and the point for a target, only if everything the core knew about it is still true. What
            counts is decided in Proof.swift. Here are only the comparison and the words for it."""
            if t is None: return None, None
            for i, f in enumerate(t["facts"]):
                e = later(f["element"])
                if e is None or any(getattr(e, k) != f[k] for k in ("role", "label", "secure") if k in f):
                    raise Refused("changed", "the same control now belongs to something else" if i else f"it is now another {e.role}" if e else "it is gone")
                if "frame" in f and (e.frame is None or any(abs(a - b) > 2 for a, b in zip(e.frame, f["frame"]))): raise Refused("changed", "it moved")
                if "enabled" in f and not e.state & ENABLED: raise Refused("changed", "it is disabled")
            e, p = later(t["element"]) if "element" in t else None, t.get("point")
            if p is None: return e, self._middle(e)
            there = at(now, p)
            if "anything" not in t and there is not e: raise Refused("changed", f"it is covered by another {there.role}" if there else "it moved")
            return there, p

        if focus is not None and focused(now) is not (None if focus < 0 else later(focus)): raise Refused("changed", "the focus moved")
        e, p = find(target)
        _, q = find(to)
        try: getattr(self, "_" + action)(round, now, e, p, q, **a)
        except Refused as r:
            # Half a text is not "not done", or the agent would type it all again.
            if self.input.mine.acted and r.kind != "cancelled": raise Refused("partly", str(r) or r.kind)
            raise
        return {}

    def _middle(self, e):
        """The middle of the part that is on the screen."""
        if e.frame is None: return None
        x0, y0 = max(0, e.frame[0]), max(0, e.frame[1])
        x1, y1 = min(self.size[0], e.frame[0] + e.frame[2]), min(self.size[1], e.frame[1] + e.frame[3])
        return ((x0 + x1) / 2, (y0 + y1) / 2) if x1 > x0 and y1 > y0 else None

    def _click(self, round, now, e, p, q, button, count, modifiers, press):
        if press and e and e.role in PRESSABLE:
            # Sent under the lock, answered outside it, so a hung page cannot hold up a release.
            self.input.post(round, lambda: self.browser.effects.send(e.path, "org.a11y.atspi.Action", "DoAction", "i", struct.pack("<i", 0)))
            return
        if p is None: raise Refused("missing")
        codes = [self.input.code(m)[0] for m in modifiers]
        self.input.move(round, p)
        for c in codes: self.input.key(round, c, 1)
        for _ in range(count):
            self.input.button(round, button, 1)
            self.input.button(round, button, 0)
        for c in reversed(codes): self.input.key(round, c, 0)

    def _hover(self, round, now, e, p, q):
        if p is None: raise Refused("missing")
        self.input.move(round, p)

    def _drag(self, round, now, e, p, q):
        if p is None or q is None: raise Refused("missing")
        self.input.move(round, p)
        self.input.button(round, 1, 1)
        for i in range(1, 21):
            time.sleep(0.01)
            self.input.move(round, (p[0] + (q[0] - p[0]) * i / 20, p[1] + (q[1] - p[1]) * i / 20))
        time.sleep(0.05)  # the page needs a moment to see where it is being dropped
        self.input.button(round, 1, 0)

    def _scroll(self, round, now, e, p, q, dx, dy):
        if p is None: raise Refused("missing")
        self.input.move(round, p)
        for distance, back, forward in ((dy, 4, 5), (dx, 6, 7)):
            # One notch of the wheel scrolls Chromium by 53 pixels.
            for _ in range(max(1, round_(abs(distance) / 53)) if distance else 0):
                self.input.button(round, forward if distance > 0 else back, 1)
                self.input.button(round, forward if distance > 0 else back, 0)
        self._catch_up(round)

    def _catch_up(self, round):
        """Waits until accessibility knows where things are after a scroll. The pixels rest after 0.2 to 0.3 s, but Chromium
        reports the new positions 0.1 to 0.4 s later, and until then the tree looks still and is wrong."""
        def wait(change, longest):
            deadline = time.time() + longest
            while time.time() < deadline and not change():
                if round != self.input.round: raise Refused("cancelled")
                time.sleep(0.03)
        def pixels():
            with self.look: return self._capture([]).get_pixels()
        def frames():
            with self.look: return [(e.path, e.frame) for e in self.browser.scan()[2]]
        seen = [None]
        def at_rest():
            last, seen[0] = seen[0], pixels()
            return last == seen[0]
        time.sleep(0.05)
        wait(at_rest, 0.6)
        old = frames()
        wait(lambda: frames() != old, 0.4)

    def _type(self, round, now, e, p, q, text):
        if e: self._focus(round, e, at_end=True)
        self._enter(round, e or focused(now), text)

    def _enter(self, round, e, text):
        """Types into `e`, which has the focus, and replaces whatever is selected there."""
        if e and e.secure: raise Refused("secure")
        self.input.prepare(text)
        shift = self.input.code("shift")[0]
        for i, c in enumerate(text):
            if i % 8 == 0 and e and not self._has_focus(e.path): raise Refused("changed", "the focus moved while typing")
            code, shifted = self.input.code(c)
            if shifted: self.input.key(round, shift, 1)
            self.input.tap(round, code)
            if shifted: self.input.key(round, shift, 0)
            time.sleep(0.004)  # posted events cannot be taken back, so never get far ahead of the page

    def _focus(self, round, e, at_end=False):
        if e.secure: raise Refused("secure")
        if e.state & FOCUSED: return
        self.input.post(round, lambda: self.browser.effects.send(e.path, COMPONENT, "GrabFocus"), acts=False)
        deadline = time.time() + 1
        while not self._has_focus(e.path):
            if time.time() > deadline: raise Refused("unsupported", "that cannot be typed into")
            time.sleep(0.01)
        if at_end: self.browser.bus.calls([(e.path, TEXT, "SetCaretOffset", "i", struct.pack("<i", len(e.value or "")))])

    def _has_focus(self, path):
        state = self.browser.bus.calls([(path, ACCESSIBLE, "GetState")])[0]
        return bool(state and struct.unpack_from("<I", state, 4)[0] & FOCUSED)

    def _setvalue(self, round, now, e, p, q, text):
        if e.secure: raise Refused("secure")
        if e.role in ("Slider", "Incrementor"):
            try: number = float(text)
            except ValueError: raise Refused("unsupported", "this control takes a number")
            body = pad(pad(marshal(VALUE), 4) + marshal("CurrentValue") + b"\1d\0", 8) + struct.pack("<d", number)
            self.input.post(round, lambda: self.browser.effects.send(e.path, PROPERTIES, "Set", "ssv", body))
            # The parts of a date say nothing to that and stay as they are. They take the digits, as from a person.
            if e.role == "Incrementor" and not self._stands_at(e.path, number):
                self._focus(round, e)
                self.input.prepare(text)
                for c in text: self.input.tap(round, self.input.code(c)[0])
        elif e.role in ("TextField", "TextArea"):
            # Chromium offers no way to set text through AT-SPI, so replace it the way a person would.
            self._focus(round, e)
            self._press(round, "a", ["control"])
            if text: self._enter(round, e, text)
            else: self._press(round, "delete", [])
        elif e.role == "PopUpButton": self._choose(round, e, text)
        else: raise Refused("unsupported", "only text fields, popups and sliders can be set; click this and choose")

    def _stands_at(self, path, number):
        """Whether a control has taken a value, which it says a moment later."""
        value = pad(marshal(VALUE), 4) + marshal("CurrentValue")
        for _ in range(10):
            r = self.browser.bus.calls([(path, PROPERTIES, "Get", "ss", value)])[0]
            if r and struct.unpack_from("<d", r, 8)[0] == number: return True
            time.sleep(0.03)
        return False

    def _choose(self, round, e, text):
        """Picks an entry by its exact name, as a person does: open the list, press the entry."""
        bus = self.browser.bus
        name = pad(marshal(ACCESSIBLE), 4) + marshal("Name")
        menu = references(bus.calls([(e.path, ACCESSIBLE, "GetChildren")])[0] or bytes(8))
        entries = references(bus.calls([(menu[0], ACCESSIBLE, "GetChildren")])[0] or bytes(8)) if menu else []
        names = [" ".join(string(n, 4).split()) if n else "" for n in bus.calls([(p, PROPERTIES, "Get", "ss", name) for p in entries])] if entries else []
        if not names: raise Refused("unsupported", "its entries are not known yet; click it and choose")
        if names.count(text) != 1: raise Refused("unsupported", f"it has no single entry with that exact name, but these: {', '.join(names[:30])}")
        entry = entries[names.index(text)]
        def press(path): self.input.post(round, lambda: self.browser.effects.send(path, "org.a11y.atspi.Action", "DoAction", "i", struct.pack("<i", 0)))
        def has(path, bit):
            state = bus.calls([(path, ACCESSIBLE, "GetState")])[0]
            return bool(state and struct.unpack_from("<I", state, 4)[0] & bit)
        def box():
            b = bus.calls([(entry, COMPONENT, "GetExtents", "u", b"\0\0\0\0")])[0]
            return struct.unpack("<iiii", b) if b else (0, 0, 0, 0)
        def wait(change, why, longest=1):
            deadline = time.time() + longest
            while not change():
                if round != self.input.round: raise Refused("cancelled")
                if time.time() > deadline: raise Refused("unsupported", why)
                time.sleep(0.03)
        press(e.path)
        wait(lambda: has(menu[0], SHOWING), "its list did not open; look at the screen")
        # With the mouse, because that closes the list. The accessibility action chooses and leaves it open, and asked again
        # for the same entry it takes the choice back, which stored an empty value.
        seen = [None]
        def rests():
            last, seen[0] = seen[0], box()
            return last == seen[0] and seen[0] != e.frame
        wait(rests, "its list keeps moving")
        for _ in range(60):
            x, y, w, h = box()
            if h > 0 and 0 <= y and y + h <= self.size[1]: break
            self._press(round, "down", [])  # brings a long list along
            time.sleep(0.02)
        else: raise Refused("unsupported", "that entry could not be reached; click it")
        self.input.move(round, (x + w / 2, y + h / 2))
        self.input.button(round, 1, 1)
        self.input.button(round, 1, 0)
        wait(lambda: not has(e.path, EXPANDED), "its list stayed open; look again")

    def _key(self, round, now, e, p, q, key, modifiers):
        e = focused(now)
        if e and e.secure: raise Refused("secure")
        self._press(round, key, modifiers)

    def _press(self, round, key, modifiers):
        codes = [self.input.code(m)[0] for m in modifiers]
        code, shifted = self.input.code(key)
        if shifted and "shift" not in modifiers: codes.append(self.input.code("shift")[0])
        for c in codes: self.input.key(round, c, 1)
        self.input.tap(round, code)
        for c in reversed(codes): self.input.key(round, c, 0)


def focused(elements): return next((e for e in elements if e.state & FOCUSED), None)


def at(elements, p):
    """The smallest element there, as `Snapshot.element(at:)` does it."""
    hits = [e for e in elements if e.frame and e.frame[0] <= p[0] < e.frame[0] + e.frame[2] and e.frame[1] <= p[1] < e.frame[1] + e.frame[3]]
    return min(hits, key=lambda e: e.frame[2] * e.frame[3], default=None)


# MARK: Server

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version, wbufsize, disable_nagle_algorithm = "HTTP/1.1", -1, True

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
        call = {"/open": desktop.open, "/attach": desktop.attach, "/observe": desktop.observe, "/perform": desktop.perform, "/release": self.release}.get(self.path)
        try: status, out = 200, call(**body)
        except Refused as r: status, out = 409, {"kind": r.kind, "message": str(r)}
        except Exception as x: status, out = 500, {"kind": "broken", "message": f"{type(x).__name__}: {x}"}
        data = json.dumps(out).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    @staticmethod
    def release(round):
        desktop.input.release(round)
        return {}

    def log_message(self, *_): pass


if __name__ == "__main__":
    desktop = Desktop()
    server = http.server.ThreadingHTTPServer(("0.0.0.0", int(sys.argv[1])), Handler)
    server.daemon_threads = True
    server.serve_forever()
