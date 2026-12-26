#!/usr/bin/env python3
"""make-logo.py: writes the app's sign to Resources/Brand and Resources/AppIcon.icns, from the numbers in
Sources/OpenDiveCore/Theme/Logo.swift and the colours in Resources/Theme/t3-chat.json. Needs node with Playwright.
Only to be run when one of the two changes. Runs on Linux and on a Mac."""
import json, math, pathlib, re, struct, subprocess, tempfile

root = pathlib.Path(__file__).resolve().parent.parent
brand = root / "Resources/Brand"
source = (root / "Sources/OpenDiveCore/Theme/Logo.swift").read_text()
theme = json.loads((root / "Resources/Theme/t3-chat.json").read_text())["cssVars"]["light"]


def number(name):
    return float(re.search(rf"\b{name} = (-?[\d.]+)", source)[1])


def hexed(token):
    """The same formulas as Theme.OKLCH.rgb. SVG readers do not all know oklch()."""
    l, c, h = map(float, theme[token][6:-1].split())
    a, b = c * math.cos(math.radians(h)), c * math.sin(math.radians(h))
    x, y, z = (l + .3963377774 * a + .2158037573 * b) ** 3, (l - .1055613458 * a - .0638541728 * b) ** 3, (l - .0894841775 * a - 1.2914855480 * b) ** 3
    linear = (4.0767416621 * x - 3.3077115913 * y + .2309699292 * z, -1.2684380046 * x + 2.6097574011 * y - .3413193965 * z, -.0041960863 * x - .7034186147 * y + 1.7076147010 * z)
    return "#" + "".join(f"{round(255 * (12.92 * v if v <= .0031308 else 1.055 * v ** (1 / 2.4) - .055)):02x}" for v in (min(1, max(0, v)) for v in linear))


sky, sea, above, below = map(hexed, ("primary", "foreground", "primary-foreground", "accent"))


def rounded(corners):
    out = []
    for i, (x, y, r) in enumerate(corners):
        def toward(q):
            d = math.hypot(q[0] - x, q[1] - y)
            return (q[0] - x) / d, (q[1] - y) / d
        a, b = toward(corners[i - 1]), toward(corners[(i + 1) % len(corners)])
        reach = r / math.tan(math.acos(a[0] * b[0] + a[1] * b[1]) / 2)
        sweep = 1 if a[0] * b[1] - a[1] * b[0] < 0 else 0
        out.append(f"{'L' if i else 'M'}{x + a[0] * reach:.2f} {y + a[1] * reach:.2f}A{r:.2f} {r:.2f} 0 0 {sweep} {x + b[0] * reach:.2f} {y + b[1] * reach:.2f}")
    return "".join(out) + "Z"


def pointer(x, y, side, grow=1.0):
    """The tile's upper left corner and its side. `grow` is for sizes where every pixel counts."""
    a, n = math.radians(number("direction")), number
    c, s, length = math.cos(a), math.sin(a), n("length") * grow
    def at(l, m, r):
        return (x + side * (n("middleX") + length * (l * c - m * s)), y + side * (n("middleY") + length * (l * s + m * c)), side * length * r)
    return rounded([at(.5, 0, n("tipRadius")), at(-.5, n("halfWidth"), n("wingRadius")), at(.5 - n("notch"), 0, n("notchRadius")), at(-.5, -n("halfWidth"), n("wingRadius"))])


def wave(x, y, side, low, down=0.0):
    w, g = number("water") + down, number("swing")
    p = [(0, w), (.1875, w - g), (.3125, w - g), (.5, w), (.6875, w + g), (.8125, w + g), (1, w)]
    q = [f"{x + side * a:.2f} {y + side * b:.2f}" for a, b in p]
    return f"M{q[0]}C{' '.join(q[1:4])}C{' '.join(q[4:7])}V{low}H{x:g}Z"


def tile(x, y, s, r):
    """Apple's continuous corners."""
    k = [(1.52866483, 0), (1.08849296, 0), (.86840694, 0), (.63149379, .07491139), (.37282383, .16905956), (.16905956, .37282383), (.07491139, .63149379), (0, .86840694), (0, 1.08849296), (0, 1.52866483)]
    def run(points):
        q = [f"{a:.2f} {b:.2f}" for a, b in points]
        return q[0] + "".join("C" + " ".join(q[i:i + 3]) for i in (1, 4, 7))
    return "M" + "L".join([run([(x + s - u * r, y + v * r) for u, v in k]), run([(x + s - u * r, y + s - v * r) for u, v in k][::-1]),
                           run([(x + u * r, y + s - v * r) for u, v in k]), run([(x + u * r, y + v * r) for u, v in k][::-1])]) + "Z"


def icon(x, y, side, grow=1.0, shape=True):
    """White reaches a little under the water, so that no seam of the ground shows between the two halves."""
    far = 1024
    clip = f'<clipPath id="tile"><path d="{tile(x, y, side, number("tileRadius") * side)}"/></clipPath>' if shape else ""
    arrow = pointer(x, y, side, grow)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <defs>{clip}<clipPath id="water"><path d="{wave(x, y, side, far)}"/></clipPath><clipPath id="air"><path d="M0 0H1024V{y + side * (number("water") + .05):.2f}H0Z"/></clipPath></defs>
  <g{' clip-path="url(#tile)"' if shape else ''}>
    <path fill="{sky}" d="M0 0H1024V1024H0Z"/>
    <path fill="{sea}" d="{wave(x, y, side, far)}"/>
    <path fill="{above}" clip-path="url(#air)" d="{arrow}"/>
    <path fill="{below}" clip-path="url(#water)" d="{arrow}"/>
  </g>
</svg>
'''


def layer(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{body}</svg>\n'


# A quarter of the way down the pointer the water parts it, so that it is the same sign in one colour.
def template(size=18):
    side = size * 1.3
    x, y = (size - side) / 2, (size - side) / 2 - side * .002
    gap = wave(x, y, side, size, .035), wave(x, y, side, size, -.035)
    a = pointer(x, y, side)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" width="{size}" height="{size}">
  <defs><clipPath id="below"><path d="{gap[0]}"/></clipPath><mask id="above" maskUnits="userSpaceOnUse" x="0" y="0" width="{size}" height="{size}"><path fill="#fff" d="M0 0H{size}V{size}H0Z"/><path fill="#000" d="{gap[1]}"/></mask></defs>
  <path mask="url(#above)" d="{a}"/><path clip-path="url(#below)" d="{a}"/>
</svg>
'''


brand.mkdir(parents=True, exist_ok=True)
(brand / "layers").mkdir(exist_ok=True)
files = {
    "app-icon.svg": icon(100, 100, 824), "app-icon-small.svg": icon(64, 64, 896, 1.1), "app-icon-square.svg": icon(0, 0, 1024, shape=False), "menu-bar.svg": template(),
    # For Icon Composer: the whole square, without corners, a file for each layer.
    "layers/1-sky.svg": layer(f'<path fill="{sky}" d="M0 0H1024V1024H0Z"/>'), "layers/2-sea.svg": layer(f'<path fill="{sea}" d="{wave(0, 0, 1024, 1024)}"/>'),
    "layers/3-pointer.svg": layer(f'<clipPath id="w"><path d="{wave(0, 0, 1024, 1024)}"/></clipPath><path fill="{above}" d="{pointer(0, 0, 1024)}"/><path fill="{below}" clip-path="url(#w)" d="{pointer(0, 0, 1024)}"/>'),
}
for name, text in files.items():
    (brand / name).write_text(text)

# Up to 32 points the tile fills more of its square and the pointer more of the tile.
sizes = [(s, "app-icon-small.svg" if s <= 32 else "app-icon.svg") for s in (16, 32, 64, 128, 256, 512, 1024)]
work = pathlib.Path(tempfile.mkdtemp())
jobs = [{"svg": files[f], "size": s, "out": str(work / f"{s}.png")} for s, f in sizes] + [{"svg": files["app-icon-square.svg"], "size": 1024, "out": str(brand / "app-icon-square-1024.png")}] \
    + [{"svg": files["menu-bar.svg"], "size": 18 * k, "out": str(brand / f"menu-bar{'' if k == 1 else f'@{k}x'}.png")} for k in (1, 2)]
subprocess.run(["node", "-e", """
const {chromium} = require('playwright'), jobs = JSON.parse(require('fs').readFileSync(0));
(async () => { const b = await chromium.launch();
  for (const j of jobs) { const p = await b.newPage({viewport: {width: j.size, height: j.size}});
    await p.setContent(`<body style="margin:0">${j.svg.replace(/width="[0-9]+" height="[0-9]+">/, `style="display:block;width:${j.size}px;height:${j.size}px">`)}</body>`);
    await p.screenshot({path: j.out, omitBackground: true}); await p.close(); }
  await b.close(); })()"""], input=json.dumps(jobs), text=True, check=True)
png = {s: (work / f"{s}.png").read_bytes() for s, _ in sizes}
(brand / "app-icon-1024.png").write_bytes(png[1024])
# What each kind of entry is for: https://en.wikipedia.org/wiki/Apple_Icon_Image_format
entries = [(b"icp4", 16), (b"icp5", 32), (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024), (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512)]
body = b"".join(kind + struct.pack(">I", len(png[s]) + 8) + png[s] for kind, s in entries)
(root / "Resources/AppIcon.icns").write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
print(sky, sea, above, below, *sorted(p.name for p in brand.iterdir()))
