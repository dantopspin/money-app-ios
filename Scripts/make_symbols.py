#!/usr/bin/env python3
"""Turn the drawn icons in Design/Icons into custom SF Symbols in the app's asset catalog.

Each built icon (24 grid, 1.75 stroke) is outlined with picosvg, then placed in an
SF Symbols template (Regular weight, medium scale) so it scales with the text and
weight around it, exactly like Apple's symbols. Run after `draw-icons build`:

    pip install picosvg
    python3 Scripts/make_symbols.py

Writes MoneyApp/Resources/Assets.xcassets/Icons/money.<name>.symbolset.
"""
import json
import pathlib
import shutil

from picosvg.svg import SVG
from picosvg.svg_transform import Affine2D

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Design" / "Icons"
OUT = ROOT / "MoneyApp" / "Resources" / "Assets.xcassets" / "Icons"

# Template geometry (point size 100). Cap height is 70.459 above the baseline.
BASELINE_S, BASELINE_M, BASELINE_L = 696.0, 1126.0, 1556.0
CAP = 70.459
# A 20-unit keyline circle becomes ~117 units, the size of Apple's circle symbol,
# so our icons sit at the same optical size as the system's.
SCALE = 5.85
LEFT = 1500.0
WIDTH = 24 * SCALE


def symbol_paths(svg_file: pathlib.Path) -> list[str]:
    pico = SVG.parse(str(svg_file)).topicosvg()
    # Grid y=12 sits on the middle of the cap height, like Apple's symbols.
    transform = Affine2D(SCALE, 0, 0, SCALE, 0, -12 * SCALE - CAP / 2)
    paths = []
    for shape in pico.shapes():
        path = shape.as_path().apply_transform(transform).round_floats(3)
        paths.append(path.d)
    return paths


def template(paths: list[str]) -> str:
    guide = 'style="fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;"'
    lines = []
    for name, base in (("S", BASELINE_S), ("M", BASELINE_M), ("L", BASELINE_L)):
        lines.append(f'<line id="Baseline-{name}" {guide} x1="263" x2="3036" y1="{base}" y2="{base}"/>')
        lines.append(f'<line id="Capline-{name}" {guide} x1="263" x2="3036" y1="{base - CAP:.3f}" y2="{base - CAP:.3f}"/>')
    lines.append(f'<line id="left-margin-Regular-M" {guide} x1="{LEFT}" x2="{LEFT}" y1="1030" y2="1150"/>')
    lines.append(f'<line id="right-margin-Regular-M" {guide} x1="{LEFT + WIDTH:.3f}" x2="{LEFT + WIDTH:.3f}" y1="1030" y2="1150"/>')
    body = "\n".join(f'   <path d="{d}"/>' for d in paths)
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
<!--template writer version: "Money Scripts/make_symbols.py"-->
<g id="Notes"/>
<g id="Guides">
 <g id="H-reference" style="fill:#27AAE1;stroke:none;" transform="matrix(1 0 0 1 339 696)">
  <path d="M0.993654 0L3.63775 0L29.3281-67.1323L30.0303-67.1323L30.0303-70.459L28.1226-70.459ZM11.6885-24.4799L46.9815-24.4799L46.2315-26.7285L12.4385-26.7285ZM55.1196 0L57.7637 0L30.6382-70.459L29.4258-70.459L29.4258-67.1323Z"/>
 </g>
 {chr(10).join(" " + l for l in lines)}
</g>
<g id="Symbols">
 <g id="Regular-M" transform="matrix(1 0 0 1 {LEFT} {BASELINE_M})">
{body}
 </g>
</g>
</svg>
'''


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    (OUT / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    names = sorted(p.stem for p in SOURCE.glob("*.svg"))
    for name in names:
        folder = OUT / f"money.{name}.symbolset"
        folder.mkdir()
        filename = f"money.{name}.svg"
        (folder / filename).write_text(template(symbol_paths(SOURCE / f"{name}.svg")))
        (folder / "Contents.json").write_text(json.dumps({
            "info": {"author": "xcode", "version": 1},
            "symbols": [{"filename": filename, "idiom": "universal"}],
        }, indent=2) + "\n")
    print(f"{len(names)} symbols → {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
