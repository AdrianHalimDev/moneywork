"""Generate matching Android vectors and PWA PNGs; requires Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ICONS = {
    "expense": [[(7, 17), (17, 7)], [(7, 7), (17, 7), (17, 17)]],
    "income": [[(17, 7), (7, 17)], [(7, 7), (7, 17), (17, 17)]],
    "scan": [
        [(8, 3), (3, 3), (3, 8)], [(16, 3), (21, 3), (21, 8)],
        [(3, 16), (3, 21), (8, 21)], [(21, 16), (21, 21), (16, 21)],
        [(8, 7), (16, 7), (16, 17), (8, 17), (8, 7)],
        [(10, 10), (14, 10)], [(10, 13), (14, 13)],
    ],
    "splitbill": [
        [(6, 3), (18, 3), (18, 21), (15, 19), (12, 21), (9, 19), (6, 21), (6, 3)],
        [(9, 7), (15, 7)], [(9, 11), (10, 11)], [(14, 11), (15, 11)],
        [(9, 15), (10, 15)], [(14, 15), (15, 15)],
    ],
}

for name, lines in ICONS.items():
    drawable = ROOT / "android/app/src/main/res/drawable" / f"quick_{name}.xml"
    paths = []
    for points in lines:
        data = "M" + " L".join(f"{x},{y}" for x, y in points)
        paths.append(f'    <path android:pathData="{data}" android:strokeColor="#1B6B45" '
                     'android:strokeWidth="2" android:strokeLineCap="round" '
                     'android:strokeLineJoin="round" android:fillColor="@android:color/transparent"/>')
    drawable.write_text(
        '<vector xmlns:android="http://schemas.android.com/apk/res/android" '
        'android:width="24dp" android:height="24dp" android:viewportWidth="24" '
        'android:viewportHeight="24">\n' + "\n".join(paths) + "\n</vector>\n",
        encoding="utf-8")
    image = Image.new("RGBA", (768, 768), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.ellipse((0, 0, 767, 767), fill="#E4F2E8")
    for points in lines:
        # 24-unit glyph centered in a 32-unit circle.
        scaled = [((x + 4) * 24, (y + 4) * 24) for x, y in points]
        draw.line(scaled, fill="#1B6B45", width=44, joint="curve")
        for x, y in scaled:
            draw.ellipse((x - 22, y - 22, x + 22, y + 22), fill="#1B6B45")
    image.resize((192, 192), Image.Resampling.LANCZOS).save(
        ROOT / "web/icons" / f"quick-{name}.png")
