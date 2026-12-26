#!/usr/bin/env python3
"""Draw the synthetic Guild Info fixtures exported by tests/guildui.lua."""
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


GOLD = "#ffc951"
WHITE = "#dce5e7"
MUTED = "#a5afb6"
BACKGROUND = "#10151a"
SECTIONS = (
    "Overview", "Characters", "Find Group", "Quests", "Loot", "Crafting",
    "Materials", "Reputation", "Sharing",
)


def font(size, bold=False):
    return ImageFont.truetype("DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf", size)


def read_models(path):
    models = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        kind, *fields = line.split("\t")
        if kind == "VIEW":
            key, title, width, height, navigation = fields
            model = dict(title=title or key, width=int(width), height=int(height),
                         navigation=navigation, rows=[], controls=[])
            models[key] = model
        elif kind == "CONTROL":
            model["controls"].append((fields[0], bool(fields[1])))
        elif kind == "SEARCH":
            model["search"] = fields[0]
        elif kind == "ROW":
            model["rows"].append((*fields, "", "", "", "", "", "")[:6])
    return models


def clipped(draw, value, face, width):
    if draw.textlength(value, font=face) <= width:
        return value
    while value and draw.textlength(value + "…", font=face) > width:
        value = value[:-1]
    return value + "…"


def button(draw, x, y, value, limit=190, selected=False):
    face = font(12)
    label = clipped(draw, value, face, limit - 18)
    width = max(65, int(draw.textlength(label, font=face)) + 20)
    draw.rectangle((x, y, x + width, y + 22), fill="#42351f" if selected else "#24333d")
    if selected:
        draw.line((x, y + 21, x + width, y + 21), fill=GOLD, width=2)
    draw.text((x + 10, y + 3), label, font=face, fill=GOLD if selected else "#c9e8ff")
    return width


def after(draw, origin, model, active):
    x0, y0 = origin
    width, height = model["width"], model["height"]
    draw.rectangle((x0, y0, x0 + width, y0 + height), fill=BACKGROUND, outline="#725b3b")
    draw.ellipse((x0 + 16, y0 + 13, x0 + 60, y0 + 57), fill="#24333d", outline="#725b3b")
    draw.text((x0 + 38, y0 + 35), "M", fill=GOLD, font=font(19), anchor="mm")
    draw.text((x0 + 70, y0 + 12), "Guild Info", fill=GOLD, font=font(19, True))
    draw.text((x0 + width - 135, y0 + 17), "Fixture Guild", fill=WHITE, font=font(12))
    draw.text((x0 + width - 24, y0 + 12), "×", fill=GOLD, font=font(20))
    draw.text((x0 + 70, y0 + 39), "Fixture Mage · 33 Mage · Silverpine Forest", fill=MUTED, font=font(12))
    draw.line((x0 + 16, y0 + 69, x0 + width - 16, y0 + 69), fill="#725b3b")
    if model["navigation"] == "sidebar":
        for i, name in enumerate(SECTIONS):
            y = y0 + 78 + i * 28 + (i // 4) * 12
            if name == active:
                draw.rectangle((x0 + 16, y, x0 + 172, y + 26), fill="#534522")
                draw.rectangle((x0 + 16, y, x0 + 19, y + 26), fill=GOLD)
            draw.rectangle((x0 + 25, y + 5, x0 + 42, y + 22), fill="#293846")
            draw.text((x0 + 33, y + 13), name[0], font=font(11), fill=MUTED, anchor="mm")
            draw.text((x0 + 49, y + 6), name, fill=GOLD if name == active else WHITE, font=font(13))
        x, y = x0 + 184, y0 + 78
    else:
        button(draw, x0 + 16, y0 + 78, "Section · " + active)
        x, y = x0 + 16, y0 + 108
    draw.text((x, y), model["title"], fill=GOLD, font=font(18, True))
    y += 28
    right = x0 + width - 30
    start = x
    if model.get("search"):
        draw.rectangle((right - 375, y - 28, right, y - 7), fill="#0c1013", outline="#725b3b")
        draw.text((right - 367, y - 25), model["search"], fill=MUTED, font=font(12))
    for control, selected in model["controls"]:
        w = max(65, int(draw.textlength(control, font=font(12))) + 20)
        if start > x and start + w > right:
            start, y = x, y + 27
        start += button(draw, start, y, control, selected=selected) + 8
    if model["controls"]:
        y += 28
    for index, (title, meta, value, action, heading, meter) in enumerate(model["rows"]):
        if y + 32 >= y0 + height - 16:
            draw.line((right + 6, y0 + 180, right + 6, y0 + height - 28), fill="#705636", width=5)
            break
        draw.rectangle((x, y, right, y + 31), fill="#302b1f" if heading else "#19222a" if index % 2 else "#13191e")
        reserved = 200 if action else int(draw.textlength(value, font=font(12))) + 20 if value else 12
        if meter:
            bar = min(82, int((right - x) * .18))
            reserved = max(reserved, bar + 14)
            start = right - 6 - bar
            draw.rectangle((start, y + 23, right - 6, y + 26), fill="#303b45")
            if float(meter) > 0:
                draw.rectangle((start, y + 23, start + int(bar * float(meter)), y + 26), fill="#9166de")
        face = font(13)
        if action:
            button(draw, x + 6 if title == action and not meta else right - max(65, int(draw.textlength(action, font=font(12))) + 20), y + 3, action)
        elif value:
            draw.text((right - 6, y + 7), value, fill=WHITE, font=font(12), anchor="ra")
        if title != action:
            draw.text((x + 6, y + (1 if meta else 7)), clipped(draw, title, face, right - x - reserved), fill=GOLD if heading else WHITE, font=face)
        if meta:
            draw.text((x + 6, y + (16 if title != action else 8)),
                      clipped(draw, meta, font(12), right - x - reserved), fill=MUTED, font=font(12))
        y += 32


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("fixture", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    models = read_models(args.fixture)
    for key, model in models.items():
        suffix = {"Loot": "equipped-compact", "Overview": "overview-comparison", "Character data": "settings"}.get(key, key.lower())
        image = Image.new("RGB", (model["width"] + 36, model["height"] + 84), "#101216")
        draw = ImageDraw.Draw(image)
        draw.text((18, 13), f"Guild Info · {model['title']}", fill=WHITE, font=font(17, True))
        active = {"Outfit": "Loot", "Character data": "Sharing"}.get(key, key)
        after(draw, (18, 43), model, active)
        draw.text((18, model["height"] + 57), "Synthetic view model · approximate client styling", fill=MUTED, font=font(12))
        image.save(args.output / f"guild-{suffix}.png")


if __name__ == "__main__":
    main()
