"""Generate multi-size app_icon.ico from packaging/app_icon.svg (no system libs required)."""
import io
import os
import sys
import subprocess

subprocess.check_call([sys.executable, "-m", "pip", "install", "--quiet", "resvg-py", "Pillow"])
from resvg_py import svg_to_bytes
from PIL import Image

# Run from repository root: python packaging/make_icon.py
# The SVG lives at packaging/app_icon.svg in the repo; fall back to root for local use.
svg_path = os.path.join("packaging", "app_icon.svg")
if not os.path.isfile(svg_path):
    svg_path = "app_icon.svg"
with open(svg_path, "r", encoding="utf-8") as f:
    svg = f.read()

png = svg_to_bytes(svg_string=svg, width=256, height=256)
img = Image.open(io.BytesIO(png)).convert("RGBA")
sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
for target in ("app_icon.ico", "windows/runner/resources/app_icon.ico"):
    img.save(target, format="ICO", sizes=sizes)
    print("wrote", target)
