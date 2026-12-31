"""Draws the Android TV launcher banner (320x180) from the app logo."""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

# ---- settings ---- #
REPO = Path(__file__).resolve().parents[2]
LOGO = REPO / "assets/images/logo/logo.png"
OUTPUT = REPO / "android/app/src/tv/res/drawable-xhdpi/tv_banner.png"
FONT = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
SIZE = (320, 180)
# drawn larger, then shrunk, for smooth edges
SCALE = 4

# ---- background ---- #
banner = Image.new("RGB", (SIZE[0] * SCALE, SIZE[1] * SCALE), "#17181c")
draw = ImageDraw.Draw(banner)

# ---- logo ---- #
logo_side = 92 * SCALE
logo = Image.open(LOGO).convert("RGBA").resize((logo_side, logo_side), Image.LANCZOS)
mask = Image.new("L", (logo_side, logo_side), 0)
ImageDraw.Draw(mask).rounded_rectangle(
    (0, 0, logo_side - 1, logo_side - 1), radius=22 * SCALE, fill=255
)
plate = Image.new("RGBA", (logo_side, logo_side), "white")
plate.alpha_composite(logo)
logo_top = (banner.height - logo_side) // 2
banner.paste(plate.convert("RGB"), (26 * SCALE, logo_top), mask)

# ---- name ---- #
text_left = 134 * SCALE
draw.text(
    (text_left, 58 * SCALE), "PiliPlus", font=ImageFont.truetype(FONT, 40 * SCALE), fill="white"
)
draw.text(
    (text_left + 2 * SCALE, 101 * SCALE), "TV", font=ImageFont.truetype(FONT, 24 * SCALE), fill="#5cb67b"
)

# ---- output ---- #
banner.resize(SIZE, Image.LANCZOS).save(OUTPUT, optimize=True)
print(f"{OUTPUT.relative_to(REPO)} written", file=sys.stderr)
