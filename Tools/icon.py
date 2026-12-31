# Draws the app icon: a flat calm blue with a white hand-drawn house and a heartbeat line. No transparency.
from PIL import Image, ImageDraw
import os
S = 4096; k = S / 1024
img = Image.new("RGB", (S, S), (46, 97, 201))
d = ImageDraw.Draw(img)
W = int(46 * k)
def line(pts):
    p = [(x * k, y * k) for x, y in pts]
    d.line(p, fill="white", width=W, joint="curve")
    for x, y in p: d.ellipse([x - W / 2, y - W / 2, x + W / 2, y + W / 2], fill="white")
line([(262, 508), (508, 268), (764, 512)])                         # roof, a little uneven as if drawn by hand
line([(338, 470), (334, 752), (692, 756), (688, 474)])             # walls and floor
line([(408, 628), (462, 626), (494, 548), (536, 694), (566, 622), (622, 624)])   # heartbeat
out = os.path.join(os.path.dirname(__file__), "..", "App/Resources/Assets.xcassets/AppIcon.appiconset")
img.resize((1024, 1024), Image.LANCZOS).save(os.path.join(out, "icon-1024.png"))
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        img.resize((size * scale, size * scale), Image.LANCZOS).save(os.path.join(out, f"mac-{size}@{scale}x.png"))
