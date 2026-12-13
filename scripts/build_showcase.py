#!/usr/bin/env python3
"""
QuestPad CurseForge & GitHub Showcase Asset Builder.

Generates:
  1. docs/showcase/questpad_logo_400.png  (400x400 CurseForge Project Avatar)
  2. docs/showcase/01_hero_banner.png     (1600x900 Hero Banner & Gallery Slide 1)
  3. Any additional 1600x900 gallery feature cards when passed in-game screenshots.

All assets in docs/ and scripts/ are excluded from the CurseForge addon ZIP via .pkgmeta.
"""
import math
import os
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageEnhance

REPO_ROOT = "/home/greg/projects/wow-addons/QuestPad"
OUT_DIR = os.path.join(REPO_ROOT, "docs", "showcase")
SCRATCH_DIR = "/home/greg/.gemini/antigravity-cli/brain/8982d567-61b6-4c9e-b503-d03a5c7242ad/scratch"
FONT_DIR = os.path.join(SCRATCH_DIR, "fonts")
LOGO_SRC = "/home/greg/.gemini/antigravity-cli/brain/8982d567-61b6-4c9e-b503-d03a5c7242ad/questpad_emblem_1797197213835.jpg"
WORLD_SRC = os.path.join(SCRATCH_DIR, "world_composite_preview_v2.jpg")


def load_font(filename, size, weight=None):
    path = os.path.join(FONT_DIR, filename)
    f = ImageFont.truetype(path, size)
    if weight is not None and hasattr(f, "set_variation_by_axes"):
        try:
            axes = f.get_variation_axes()
            vals = []
            for ax in axes:
                tag = ax["name"].decode("utf-8", "ignore").lower() if isinstance(ax["name"], bytes) else str(ax["name"]).lower()
                if "weight" in tag or "wght" in tag:
                    vals.append(weight)
                else:
                    vals.append(ax.get("default", ax.get("minimum", 14)))
            f.set_variation_by_axes(vals)
        except Exception:
            pass
    return f


def make_gradient_bar(w, h, top_rgb, bot_rgb, top_a=255, bot_a=255):
    im = Image.new("RGBA", (w, h))
    px = im.load()
    for y in range(h):
        t = y / max(1, h - 1)
        r = int(top_rgb[0] * (1 - t) + bot_rgb[0] * t)
        g = int(top_rgb[1] * (1 - t) + bot_rgb[1] * t)
        b = int(top_rgb[2] * (1 - t) + bot_rgb[2] * t)
        a = int(top_a * (1 - t) + bot_a * t)
        for x in range(w):
            px[x, y] = (r, g, b, a)
    return im


def heal_world_composite(im_rgb):
    """Remove the thin 1-2px yellow crosshair row from our preview composite so Slide 1 is spotless."""
    im = im_rgb.copy()
    w, h = im.size
    px = im.load()
    # The crosshair line in 1024x683 world_composite_preview_v2.jpg sits right around y=346..362
    for yy in range(348, 358):
        for x in range(110, 910):
            r, g, b = px[x, yy]
            if (r > 130 and g > 115 and b < 95) or (r > 110 and g > 100 and (r - b) > 40 and (g - b) > 30):
                ru, gu, bu = px[x, yy - 4]
                rd, gd, bd = px[x, yy + 4]
                px[x, yy] = ((ru + rd) // 2, (gu + gd) // 2, (bu + bd) // 2)
    return im


def draw_gold_divider(draw, x0, x1, y, with_diamond=True):
    # Subtle faded gold rule with glowing center diamond
    cx = (x0 + x1) // 2
    half = max(1, (x1 - x0) // 2)
    for x in range(x0, x1):
        d = abs(x - cx) / half
        fade = max(0.0, 1.0 - d * d)
        a = int(45 + 165 * fade)
        draw.point((x, y), fill=(216, 174, 92, a))
    if with_diamond:
        r = 6
        pts = [(cx, y - r), (cx + r, y), (cx, y + r), (cx - r, y)]
        draw.polygon(pts, fill=(242, 206, 118, 255), outline=(140, 102, 40, 255))
        draw.polygon([(cx, y - 3), (cx + 3, y), (cx, y + 3), (cx - 3, y)], fill=(79, 215, 255, 255))


def draw_mini_icon(draw, kind, cx, cy):
    """Draw crisp vector gold-and-cyan RPG feature icons in the bottom callout strip."""
    gold = (242, 204, 112, 255)
    cyan = (62, 214, 255, 255)
    dark = (8, 22, 38, 255)
    if kind == "map":
        # Stylized compass / globe circle
        draw.ellipse([cx - 15, cy - 15, cx + 15, cy + 15], outline=gold, width=2)
        draw.polygon([(cx, cy - 12), (cx + 4, cy), (cx, cy + 12), (cx - 4, cy)], fill=cyan)
        draw.ellipse([cx - 3, cy - 3, cx + 3, cy + 3], fill=gold)
    elif kind == "gps":
        # Waypoint pin + curved route arc
        draw.ellipse([cx - 11, cy - 16, cx + 11, cy + 6], outline=gold, width=2)
        draw.polygon([(cx - 8, cy + 3), (cx + 8, cy + 3), (cx, cy + 16)], fill=gold)
        draw.ellipse([cx - 5, cy - 10, cx + 5, cy], fill=cyan)
    elif kind == "dungeon":
        # Shield / crest + upgrade chevron
        draw.polygon([(cx - 13, cy - 13), (cx + 13, cy - 13), (cx + 11, cy + 4), (cx, cy + 16), (cx - 11, cy + 4)], outline=gold, fill=dark)
        draw.line([(cx - 13, cy - 13), (cx + 13, cy - 13), (cx + 11, cy + 4), (cx, cy + 16), (cx - 11, cy + 4), (cx - 13, cy - 13)], fill=gold, width=2)
        draw.polygon([(cx, cy - 7), (cx + 7, cy + 2), (cx + 3, cy + 2), (cx + 3, cy + 8), (cx - 3, cy + 8), (cx - 3, cy + 2), (cx - 7, cy + 2)], fill=cyan)
    elif kind == "find":
        # Magnifying glass + spark
        draw.ellipse([cx - 13, cy - 13, cx + 7, cy + 7], outline=gold, width=3)
        draw.line([(cx + 5, cy + 5), (cx + 15, cy + 15)], fill=gold, width=4)
        draw.ellipse([cx - 6, cy - 6, cx, cy], fill=cyan)


def build_logo():
    os.makedirs(OUT_DIR, exist_ok=True)
    im = Image.open(LOGO_SRC).convert("RGBA").resize((400, 400), Image.Resampling.LANCZOS)
    # Subtle crisp gold inner border frame (2px) so it pops on dark & light CurseForge backgrounds
    draw = ImageDraw.Draw(im)
    draw.rectangle([2, 2, 397, 397], outline=(218, 176, 92, 210), width=3)
    draw.rectangle([7, 7, 392, 392], outline=(62, 205, 255, 85), width=1)
    out_path = os.path.join(OUT_DIR, "questpad_logo_400.png")
    im.save(out_path, optimize=True)
    print("Wrote", out_path)


def build_hero_banner(world_img_path=WORLD_SRC, out_name="01_hero_banner.png"):
    os.makedirs(OUT_DIR, exist_ok=True)
    W, H = 1600, 900
    canvas = Image.new("RGBA", (W, H), (4, 18, 34, 255))

    # 1. Center Showcase Map Layer (spans full width cleanly with subtle top/bottom dark vignette fade)
    map_im = Image.open(world_img_path).convert("RGB")
    if world_img_path == WORLD_SRC:
        map_im = heal_world_composite(map_im)
    # Enhance slightly for crisp showcase clarity
    map_im = ImageEnhance.Contrast(map_im).enhance(1.05)
    map_im = ImageEnhance.Color(map_im).enhance(1.06)

    # Fit generously across the 1600px frame (full lush wide ocean panorama!) while keeping Teldrassil & Galleon cleanly inside y=156..768
    mw, mh = map_im.size
    target_h = 740
    target_w = int(round(mw * (target_h / mh)))
    # Slightly widen horizontally by 1.15x so ocean creatures & continents fill the 16:9 showcase cleanly edge-to-edge
    target_w = min(W, int(round(target_w * 1.18)))
    map_resized = map_im.resize((target_w, target_h), Image.Resampling.LANCZOS).convert("RGBA")

    # Seamless deep sapphire ocean background behind edges
    bg_blur = map_resized.resize((W, H), Image.Resampling.BICUBIC).filter(ImageFilter.GaussianBlur(radius=32))
    bg_dark = Image.new("RGBA", (W, H), (3, 14, 28, 130))
    canvas = Image.alpha_composite(bg_blur, bg_dark)

    # Paste centered map with soft feathered left/right edge fade if narrower than W
    mx = (W - target_w) // 2
    my = 152 + (620 - target_h) // 2
    edge_mask = Image.new("L", (target_w, target_h), 255)
    em_px = edge_mask.load()
    fade_x = 110 if target_w < W - 20 else 0
    for x in range(fade_x):
        v = int(255 * (x / fade_x))
        for y in range(target_h):
            em_px[x, y] = v
            em_px[target_w - 1 - x, y] = v
    map_resized.putalpha(edge_mask)
    canvas.alpha_composite(map_resized, (mx, my))

    # 2. Sleek Top Header Banner (smooth gradient fading into the ocean)
    top_bar = make_gradient_bar(W, 195, (5, 16, 30), (5, 16, 30), top_a=252, bot_a=0)
    top_solid = make_gradient_bar(W, 152, (4, 14, 26), (7, 22, 38), top_a=248, bot_a=232)
    canvas.alpha_composite(top_bar, (0, 0))
    canvas.alpha_composite(top_solid, (0, 0))

    # 3. Sleek Bottom Callout Banner (smooth gradient fading from ocean into midnight navy)
    bot_fade = make_gradient_bar(W, 175, (5, 16, 30), (4, 13, 24), top_a=0, bot_a=252)
    bot_solid = make_gradient_bar(W, 128, (6, 18, 32), (3, 11, 22), top_a=236, bot_a=252)
    canvas.alpha_composite(bot_fade, (0, H - 175))
    canvas.alpha_composite(bot_solid, (0, H - 128))

    # 4. Crisp QuestPad Emblem Logo in Header
    logo = Image.open(LOGO_SRC).convert("RGBA").resize((104, 104), Image.Resampling.LANCZOS)
    # Soft cyan glow behind logo
    glow = Image.new("RGBA", (132, 132), (0, 0, 0, 0))
    gdr = ImageDraw.Draw(glow)
    gdr.ellipse([10, 10, 122, 122], fill=(45, 200, 255, 70))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=14))
    canvas.alpha_composite(glow, (124, 11))

    # Rounded square mask for logo
    lmask = Image.new("L", (104, 104), 0)
    ImageDraw.Draw(lmask).rounded_rectangle([0, 0, 103, 103], radius=16, fill=255)
    logo.putalpha(lmask)
    canvas.alpha_composite(logo, (138, 25))

    draw = ImageDraw.Draw(canvas)
    draw.rounded_rectangle([137, 24, 243, 130], radius=16, outline=(224, 182, 96, 220), width=2)

    # 5. Header Typography: Brand Title + Vertical Gold Rule + Hero Tagline
    f_brand = load_font("Montserrat.ttf", 72, weight=800)
    f_head  = load_font("Montserrat.ttf", 30, weight=700)
    f_sub   = load_font("Inter.ttf", 21, weight=500)
    f_feat  = load_font("Montserrat.ttf", 19, weight=700)
    f_fsub  = load_font("Inter.ttf", 15, weight=500)
    f_foot  = load_font("Inter.ttf", 15, weight=500)

    # "QuestPad" in crisp warm-white + gold-cyan accent shadow
    bx, by = 264, 34
    draw.text((bx + 2, by + 3), "Quest", font=f_brand, fill=(0, 0, 0, 180))
    draw.text((bx, by), "Quest", font=f_brand, fill=(246, 249, 255, 255))
    qw = int(draw.textlength("Quest", font=f_brand))
    draw.text((bx + qw + 2, by + 3), "Pad", font=f_brand, fill=(0, 0, 0, 180))
    draw.text((bx + qw, by), "Pad", font=f_brand, fill=(244, 206, 114, 255))

    # Vertical gold divider
    vx = 682
    draw.line([(vx, 30), (vx, 124)], fill=(214, 174, 92, 165), width=2)

    # Tagline right of divider
    draw.text((vx + 28, 34), "Satellite maps. Real Azeroth GPS.", font=f_head, fill=(240, 246, 255, 255))
    draw.text((vx + 28, 78), "Auto-Pilot tours, 34 dungeon loot maps & 1-tap Quick Find.", font=f_sub, fill=(168, 202, 228, 240))
    draw.text((vx + 28, 106), "Built for WoW: Forever 1.60.1  •  PlayStation, Xbox & Mouse/Keyboard", font=f_fsub, fill=(92, 214, 255, 235))

    # Gold hairline dividers framing the map viewport
    draw_gold_divider(draw, 48, W - 48, 152, with_diamond=True)
    draw_gold_divider(draw, 48, W - 48, H - 128, with_diamond=False)

    # 6. Bottom 4-Column Feature Callout Strip
    cols = [
        ("map",     "SATELLITE MAPS",    "World, Continent & Zone Terrain"),
        ("gps",     "REAL AZEROTH GPS",  "Roads, Flights, Boats & Tours"),
        ("dungeon", "34 DUNGEON MAPS",   "Boss Loot + Live Upgrade Badges"),
        ("find",    "1-TAP QUICK FIND",  "Repair, Inn, Trainer, Bank & Rares"),
    ]
    col_w = (W - 120) // 4
    y_top = H - 106
    for i, (ico, title, desc) in enumerate(cols):
        x0 = 60 + i * col_w
        if i > 0:
            draw.line([(x0 - 12, H - 110), (x0 - 12, H - 54)], fill=(214, 174, 92, 85), width=1)
        draw_mini_icon(draw, ico, x0 + 28, y_top + 22)
        draw.text((x0 + 58, y_top + 2), title, font=f_feat, fill=(244, 210, 124, 255))
        draw.text((x0 + 58, y_top + 27), desc, font=f_fsub, fill=(192, 214, 232, 235))

    # Bottom micro footer line
    foot_txt = "Zero Combat Taint  •  100% Free & Open Source (GPL-3.0)  •  Requires QuestieDB"
    fw = draw.textlength(foot_txt, font=f_foot)
    draw.text(((W - fw) // 2, H - 30), foot_txt, font=f_foot, fill=(138, 172, 198, 220))

    # Subtle outer gold hairline frame
    draw.rectangle([1, 1, W - 2, H - 2], outline=(214, 174, 92, 110), width=2)

    out_path = os.path.join(OUT_DIR, out_name)
    canvas.convert("RGB").save(out_path, optimize=True)
    print("Wrote", out_path)


def build_feature_slide(screenshot_path, out_name, headline, subtitle, callouts):
    """Reusable 1600x900 gallery feature slide template for live v1.1.0 screenshots."""
    os.makedirs(OUT_DIR, exist_ok=True)
    W, H = 1600, 900
    canvas = Image.new("RGBA", (W, H), (4, 16, 30, 255))

    shot = Image.open(screenshot_path).convert("RGB")
    # Frame screenshot cleanly in y=132..804 (max 1480x672) with soft shadow & gold hairline
    max_w, max_h = 1480, 672
    sw, sh = shot.size
    scale = min(max_w / sw, max_h / sh)
    nw, nh = int(round(sw * scale)), int(round(sh * scale))
    shot_r = shot.resize((nw, nh), Image.Resampling.LANCZOS).convert("RGBA")

    # Ambient blurred dark backdrop
    bg = shot.resize((W, H), Image.Resampling.BICUBIC).filter(ImageFilter.GaussianBlur(radius=42)).convert("RGBA")
    canvas = Image.alpha_composite(bg, Image.new("RGBA", (W, H), (4, 14, 26, 205)))

    sx = (W - nw) // 2
    sy = 134 + (672 - nh) // 2
    # Drop shadow
    shad = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shad).rounded_rectangle([sx - 4, sy + 6, sx + nw + 4, sy + nh + 14], radius=10, fill=(0, 0, 0, 170))
    shad = shad.filter(ImageFilter.GaussianBlur(radius=14))
    canvas = Image.alpha_composite(canvas, shad)
    canvas.alpha_composite(shot_r, (sx, sy))

    draw = ImageDraw.Draw(canvas)
    draw.rectangle([sx - 2, sy - 2, sx + nw + 1, sy + nh + 1], outline=(218, 178, 94, 210), width=2)

    # Header bar
    logo = Image.open(LOGO_SRC).convert("RGBA").resize((66, 66), Image.Resampling.LANCZOS)
    lmask = Image.new("L", (66, 66), 0)
    ImageDraw.Draw(lmask).rounded_rectangle([0, 0, 65, 65], radius=12, fill=255)
    logo.putalpha(lmask)
    canvas.alpha_composite(logo, (60, 26))
    draw.rounded_rectangle([59, 25, 127, 93], radius=12, outline=(224, 182, 96, 215), width=2)

    f_head = load_font("Montserrat.ttf", 36, weight=800)
    f_sub  = load_font("Inter.ttf", 20, weight=500)
    f_pill = load_font("Montserrat.ttf", 16, weight=700)

    draw.text((146, 26), headline, font=f_head, fill=(246, 249, 255, 255))
    draw.text((146, 72), subtitle, font=f_sub, fill=(154, 204, 232, 240))
    draw_gold_divider(draw, 48, W - 48, 114, with_diamond=False)

    # Bottom pill callouts
    if callouts:
        pill_txt = "    •    ".join(callouts)
        pw = draw.textlength(pill_txt, font=f_pill)
        draw.text(((W - pw) // 2, H - 54), pill_txt, font=f_pill, fill=(242, 206, 120, 245))

    draw.rectangle([1, 1, W - 2, H - 2], outline=(214, 174, 92, 110), width=2)
    out_path = os.path.join(OUT_DIR, out_name)
    canvas.convert("RGB").save(out_path, optimize=True)
    print("Wrote", out_path)


if __name__ == "__main__":
    build_logo()
    build_hero_banner()
