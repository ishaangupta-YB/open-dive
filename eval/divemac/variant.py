#!/usr/bin/env python3
"""The same saved screens, sent another way: variant.py <screens> <new folder> <what>. Each is one switch, to be measured alone (P3B-E).

  window   only the window in front, with a small edge
  none     no picture at all, only the list
  grid     the whole picture, with the number of each nameless control beside it"""
import io, json, pathlib, sys
from PIL import Image, ImageDraw

source, out, what = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
out.mkdir(parents=True, exist_ok=True)
CONTROL = {"Button", "MenuButton", "PopUpButton", "CheckBox", "RadioButton", "Link"}
changed = 0
for path in sorted(source.glob("*.json")):
    s, picture = json.loads(path.read_text()), source / (path.stem + ".sent.jpg")
    if picture.exists() and s.get("sent") and what != "none":
        image, view = Image.open(picture).convert("RGB"), s["sent"]
        screen, size = view["screen"], view["image"]
        scale = size["width"] / screen["size"]["width"]
        if what == "window":
            w = next((e["frame"] for e in s["elements"] if e["role"] in ("Window", "Sheet", "Dialog") and e.get("frame")), None)
            if w:
                left, top = max(w["origin"]["x"] - 8, screen["origin"]["x"]), max(w["origin"]["y"] - 8, screen["origin"]["y"])
                right = min(w["origin"]["x"] + w["size"]["width"] + 8, screen["origin"]["x"] + screen["size"]["width"])
                bottom = min(w["origin"]["y"] + w["size"]["height"] + 8, screen["origin"]["y"] + screen["size"]["height"])
                # What hangs out of the window belongs to it: menus, popovers, a sheet.
                px = [round((left - screen["origin"]["x"]) * scale), round((top - screen["origin"]["y"]) * scale), round((right - screen["origin"]["x"]) * scale), round((bottom - screen["origin"]["y"]) * scale)]
                image = image.crop(px)
                s["sent"] = {**view, "screen": {"origin": {"x": screen["origin"]["x"] + px[0] / scale, "y": screen["origin"]["y"] + px[1] / scale}, "size": {"width": image.width / scale, "height": image.height / scale}},
                             "image": {"width": image.width, "height": image.height}}
                changed += 1
        else:
            draw = ImageDraw.Draw(image)
            for e in s["elements"]:
                f = e.get("frame")
                if e["role"] not in CONTROL or e["label"].strip() or not f: continue
                x, y = (f["origin"]["x"] - screen["origin"]["x"]) * scale, (f["origin"]["y"] - screen["origin"]["y"]) * scale
                n = str(e["id"]["index"]); box = draw.textbbox((x + 1, y - 9), n)
                draw.rectangle((box[0] - 1, box[1] - 1, box[2] + 1, box[3] + 1), fill=(255, 230, 0)); draw.text((x + 1, y - 9), n, fill=(0, 0, 0))
                changed += 1
        image.save(out / picture.name, quality=88)
    elif what == "none": s["sent"], changed = None, changed + 1
    (out / path.name).write_text(json.dumps(s))
print(what, "changed", changed)
