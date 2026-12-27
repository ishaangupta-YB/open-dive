#!/usr/bin/env python3
"""The same saved screens, sent another way: variant.py <screens> <new folder> <what>. Each is one switch, to be measured alone (P3B-E).

  window   only the window in front, with a small edge
  none     no picture at all, only the list
  double   the window in front at twice the size
  grid     the whole picture, with the number of each nameless control on it
  both     the window in front at twice the size, with the numbers
  sheet    the whole picture, and below it every nameless control three times as large with its number
  signs    the same sheet as a second picture, as the app sends it (SignSheet.layout)
With "+full" the pieces come from the picture at full size and not from the one that is sent: signs+full, window+full. The window is then as large as
the limit allows (1.15 million pixels). This shows only on Retina and large displays."""
import json, pathlib, sys
from PIL import Image, ImageDraw, ImageFont

source, out, what = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3].removesuffix("+full")
full = sys.argv[3].endswith("+full")
out.mkdir(parents=True, exist_ok=True)
CONTROL = {"Button", "MenuButton", "PopUpButton", "CheckBox", "RadioButton", "Link"}
changed = 0
for path in sorted(source.glob("*.json")):
    s, picture = json.loads(path.read_text()), source / (path.stem + ".sent.jpg")
    if picture.exists() and s.get("sent") and what != "none":
        image, view = Image.open(picture).convert("RGB"), s["sent"]
        screen, size = view["screen"], view["image"]
        scale = size["width"] / screen["size"]["width"]
        large = next((source / (path.stem.removesuffix("-blind") + e) for e in (".png", ".jpg") if (source / (path.stem.removesuffix("-blind") + e)).exists()), None) if full else None
        whole = Image.open(large).convert("RGB") if large else image
        k_full = whole.width / screen["size"]["width"]
        if what == "signs":
            cells, x, y, high, wide = [], 10, 10, 0, 0
            for e in s["elements"]:
                f = e.get("frame")
                big = f and max(f["size"]["width"], f["size"]["height"]) > 17
                if e["role"] not in ("Button", "MenuButton", "PopUpButton", "Link") and not (e["role"] in ("CheckBox", "RadioButton") and big) or e["subrole"] in ("CloseButton", "MinimizeButton", "FullScreenButton", "ZoomButton", "Switch") or e["label"].strip() or not f: continue
                a, b, w, h = f["origin"]["x"], f["origin"]["y"], f["size"]["width"], f["size"]["height"]
                if not (6 <= w <= 64 and 6 <= h <= 64) or a < screen["origin"]["x"] or b < screen["origin"]["y"] or a + w > screen["origin"]["x"] + screen["size"]["width"] or b + h > screen["origin"]["y"] + screen["size"]["height"] or len(cells) == 60: continue
                bw, bh = max(round(3 * w), 60) + 12, round(3 * h) + 38
                if x + bw + 10 > 1200: x, y, high = 10, y + high + 10, 0
                cells.append((e["id"]["index"], whole.crop((round((a - screen["origin"]["x"] - 1) * k_full), round((b - screen["origin"]["y"] - 1) * k_full), round((a - screen["origin"]["x"] + w + 1) * k_full), round((b - screen["origin"]["y"] + h + 1) * k_full))).resize((round(3 * w), round(3 * h)), Image.LANCZOS), x, y, bw, bh))
                x += bw + 10; high = max(high, bh); wide = max(wide, x)
            if cells:
                sheet = Image.new("RGB", (wide, y + high + 10), (255, 255, 255)); draw = ImageDraw.Draw(sheet)
                for n, part, a, b, bw, bh in cells:
                    sheet.paste(part, (a + (bw - part.width) // 2, b + 6)); draw.rectangle((a, b, a + bw, b + bh), outline=(115, 115, 115), width=2)
                    draw.text((a + bw / 2, b + bh - 15), f"e{n}", fill=(180, 0, 0), font=ImageFont.load_default(19), anchor="mm")
                sheet.save(out / (path.stem + ".signs.jpg"), quality=85); s["signs"] = {"width": sheet.width, "height": sheet.height}
            changed += bool(cells)
        if what == "sheet":
            cells = []
            for e in s["elements"]:
                f = e.get("frame")
                if e["role"] not in CONTROL or e["label"].strip() or not f or not 6 <= f["size"]["width"] <= 64 or not 6 <= f["size"]["height"] <= 64: continue
                if any("zoom the window" in h for h in e["hints"]) or e["subrole"] in ("CloseButton", "MinimizeButton", "FullScreenButton", "ZoomButton"): continue
                x, y = (f["origin"]["x"] - screen["origin"]["x"]) * scale, (f["origin"]["y"] - screen["origin"]["y"]) * scale
                part = image.crop((round(x) - 2, round(y) - 2, round(x + f["size"]["width"] * scale) + 2, round(y + f["size"]["height"] * scale) + 2))
                cells.append((e["id"]["index"], part.resize((part.width * 3, part.height * 3), Image.LANCZOS)))
            if cells:
                rows, x, y, high, font = [], 8, 30, 0, ImageFont.load_default(18)
                for n, part in cells[:80]:
                    if x + part.width + 60 > image.width: x, y, high = 8, y + high + 8, 0
                    rows.append((x, y, n, part)); x += part.width + 60; high = max(high, part.height, 24)
                full = Image.new("RGB", (image.width, image.height + y + high + 8), (255, 255, 255)); full.paste(image, (0, 0)); draw = ImageDraw.Draw(full)
                draw.text((8, image.height + 6), "Controls without a name, enlarged, each after its id in the list. Not part of the screen:", fill=(0, 0, 0), font=font)
                for x, y, n, part in rows: draw.text((x, image.height + y + part.height // 2 - 10), f"e{n}", fill=(180, 0, 0), font=font); full.paste(part, (x + 46, image.height + y))
                image = full
                s["sent"] = {**view, "screen": {"origin": screen["origin"], "size": {"width": image.width / scale, "height": image.height / scale}}, "image": {"width": image.width, "height": image.height}}
            changed += bool(cells)
        if what in ("grid", "both"):
            big = what == "both"
            if big: image = image.resize((image.width * 2, image.height * 2), Image.LANCZOS)
            zoom, draw = scale * (2 if big else 1), ImageDraw.Draw(image)
            for e in s["elements"]:
                f = e.get("frame")
                if e["role"] not in CONTROL or e["label"].strip() or not f: continue
                x, y = (f["origin"]["x"] - screen["origin"]["x"]) * zoom, (f["origin"]["y"] - screen["origin"]["y"]) * zoom
                n = f"e{e['id']['index']}"; above = y - (18 if big else 10)
                font = ImageFont.load_default(16 if big else 10)
                box = draw.textbbox((x + 1, above), n, font=font)
                draw.rectangle((box[0] - 1, box[1] - 1, box[2] + 1, box[3] + 1), fill=(255, 230, 0)); draw.text((x + 1, above), n, fill=(0, 0, 0), font=font)
            changed += 1
        if what not in ("grid", "sheet", "signs"):
            zoom = 2 if what in ("double", "both") else 1
            if what == "double": image = image.resize((image.width * 2, image.height * 2), Image.LANCZOS)
            w = next((e["frame"] for e in s["elements"] if e["role"] in ("Window", "Sheet", "Dialog") and e.get("frame")), None) or screen
            left, top = max(w["origin"]["x"] - 8, screen["origin"]["x"]), max(w["origin"]["y"] - 8, screen["origin"]["y"])
            right = min(w["origin"]["x"] + w["size"]["width"] + 8, screen["origin"]["x"] + screen["size"]["width"])
            bottom = min(w["origin"]["y"] + w["size"]["height"] + 8, screen["origin"]["y"] + screen["size"]["height"])
            k = scale * zoom
            if full: image, k = whole, k_full
            px = [round((left - screen["origin"]["x"]) * k), round((top - screen["origin"]["y"]) * k), round((right - screen["origin"]["x"]) * k), round((bottom - screen["origin"]["y"]) * k)]
            image = image.crop(px)
            if full and image.width * image.height > 1_150_000:
                f = (1_150_000 / image.width / image.height) ** .5
                image, k = image.resize((int(image.width * f), int(image.height * f)), Image.LANCZOS), k * f
                px = [px[0] * f, px[1] * f]
            s["sent"] = {**view, "screen": {"origin": {"x": screen["origin"]["x"] + px[0] / k, "y": screen["origin"]["y"] + px[1] / k}, "size": {"width": image.width / k, "height": image.height / k}},
                         "image": {"width": image.width, "height": image.height}}
            changed += what != "both"
        image.save(out / picture.name, quality=88)
    elif what == "none": s["sent"], changed = None, changed + 1
    (out / path.name).write_text(json.dumps(s))
print(what, "changed", changed)
