#!/usr/bin/env python3
"""AgentLid native macOS 26/27 Liquid Glass icon generator using Apple's Icon Composer (ictool).

Generates:
  - assets/AppIcon.icon/        (layered Apple Icon Composer document)
  - assets/icon.png             (512px Apple-rendered macOS squircle icon for README)
  - build/icon-1024.png         (1024px Apple-rendered macOS squircle icon for .icns bundling)
"""
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ICTOOL = Path("/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool")

# Refined Apple midnight slate-indigo gradient (calm dark-pro backdrop like macOS Focus / Sleep / Terminal)
BG_LIGHT = ("#2D3C5C", "#131B2E")
BG_DARK = ("#1B2233", "#0B0E17")

SVG_HEAD = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'


def rgb(hex_color: str) -> str:
    h = hex_color.lstrip("#")
    return "srgb:" + ",".join(f"{int(h[i:i + 2], 16) / 255:.5f}" for i in (0, 2, 4)) + ",1.00000"


def glow_svg() -> str:
    """Layer 1 (background ambiance): warm amber halo softly illuminating behind the lid seam and AI spark."""
    return (
        f'{SVG_HEAD}'
        '<defs>'
        '<radialGradient id="seamGlow" cx="50%" cy="61%" r="36%">'
        '<stop offset="0%" stop-color="#FFB62E" stop-opacity="0.72"/>'
        '<stop offset="50%" stop-color="#FF8C1A" stop-opacity="0.22"/>'
        '<stop offset="100%" stop-color="#FF8C1A" stop-opacity="0"/>'
        '</radialGradient>'
        '<radialGradient id="sparkGlow" cx="50%" cy="35%" r="24%">'
        '<stop offset="0%" stop-color="#FFD066" stop-opacity="0.42"/>'
        '<stop offset="100%" stop-color="#FFB62E" stop-opacity="0"/>'
        '</radialGradient>'
        '</defs>'
        '<ellipse cx="512" cy="610" rx="380" ry="220" fill="url(#seamGlow)"/>'
        '<circle cx="512" cy="356" r="220" fill="url(#sparkGlow)"/>'
        '</svg>\n'
    )


def base_svg() -> str:
    """Layer 2: crisp MacBook lower chassis with flat top edge, centered thumb notch, and rounded bottom corners."""
    # Flat top at y=602 (meets lid cleanly), thumb notch dipping to y=628, generous rounded bottom at y=694
    d = (
        "M 184 602 "
        "L 426 602 "
        "C 440 602, 444 628, 464 628 "
        "L 560 628 "
        "C 580 628, 584 602, 598 602 "
        "L 840 602 "
        "C 852 602, 860 610, 860 622 "
        "L 860 644 "
        "C 860 674, 836 696, 806 696 "
        "L 218 696 "
        "C 188 696, 164 674, 164 644 "
        "L 164 622 "
        "C 164 610, 172 602, 184 602 Z"
    )
    return f'{SVG_HEAD}<path d="{d}" fill="#DCE4F2"/></svg>\n'


def spark_svg() -> str:
    """Layer 3: luminous warm-amber Agent glow bar inside the seam + plump Apple-style 4-point spark."""
    # Narrow golden light bar glowing right inside the closed-lid seam & thumb notch
    seam_bar = '<rect x="336" y="572" width="352" height="44" rx="22" fill="#FFB830"/>'
    # Plump, friendly Apple Intelligence-inspired 4-point star with soft rounded curves (centered at 512, 354)
    star = (
        '<path d="'
        'M 512 268 '
        'C 522 268, 534 328, 598 344 '
        'C 608 347, 608 361, 598 364 '
        'C 534 380, 522 440, 512 440 '
        'C 502 440, 490 380, 426 364 '
        'C 416 361, 416 347, 426 344 '
        'C 490 328, 502 268, 512 268 Z'
        '" fill="#FFC44D"/>'
    )
    return f'{SVG_HEAD}{seam_bar}{star}</svg>\n'


def lid_svg() -> str:
    """Layer 4 (top): sleek closed MacBook top lid with crisp flat bottom edge and tapered perspective."""
    # Sleek tapered aluminum lid resting right above the glowing seam (y: 492..588)
    d = (
        "M 262 492 "
        "L 762 492 "
        "C 786 492, 804 506, 816 528 "
        "L 838 568 "
        "C 844 579, 836 588, 824 588 "
        "L 200 588 "
        "C 188 588, 180 579, 186 568 "
        "L 208 528 "
        "C 220 506, 238 492, 262 492 Z"
    )
    return f'{SVG_HEAD}<path d="{d}" fill="#F6F9FF"/></svg>\n'


def write_icon_bundle(dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    (dst / "Assets").mkdir(parents=True)
    (dst / "Assets/1-glow.svg").write_text(glow_svg(), encoding="utf-8")
    (dst / "Assets/2-base.svg").write_text(base_svg(), encoding="utf-8")
    (dst / "Assets/3-spark.svg").write_text(spark_svg(), encoding="utf-8")
    (dst / "Assets/4-lid.svg").write_text(lid_svg(), encoding="utf-8")

    tinted_white = [{"value": "automatic"}, {"appearance": "tinted", "value": {"solid": rgb("#FFFFFF")}}]
    doc = {
        "fill-specializations": [
            {"value": {"linear-gradient": [rgb(BG_LIGHT[0]), rgb(BG_LIGHT[1])]}},
            {"appearance": "dark", "value": {"linear-gradient": [rgb(BG_DARK[0]), rgb(BG_DARK[1])]}},
        ],
        "groups": [
            {
                "name": "4 lid",
                "layers": [{"name": "lid", "image-name": "4-lid.svg", "glass": True, "fill-specializations": tinted_white}],
                "shadow": {"kind": "neutral", "opacity": 0.45},
                "translucency": {"enabled": True, "value": 0.16},
            },
            {
                "name": "3 spark",
                "layers": [{"name": "spark", "image-name": "3-spark.svg", "glass": True, "fill-specializations": tinted_white}],
                "shadow": {"kind": "neutral", "opacity": 0.35},
                "translucency": {"enabled": False, "value": 0},
            },
            {
                "name": "2 base",
                "layers": [{"name": "base", "image-name": "2-base.svg", "glass": True, "fill-specializations": tinted_white}],
                "shadow": {"kind": "neutral", "opacity": 0.45},
                "translucency": {"enabled": True, "value": 0.10},
            },
            {
                "name": "1 glow",
                "layers": [{
                    "name": "glow",
                    "image-name": "1-glow.svg",
                    "glass": False,
                    "hidden-specializations": [{"value": False}, {"appearance": "tinted", "value": True}],
                }],
                "shadow": {"kind": "none", "opacity": 0},
                "specular": False,
            },
        ],
        "supported-platforms": {"squares": "shared"},
    }
    (dst / "icon.json").write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")


def render_macos_icon(icon_bundle: Path, out_1024: Path, out_512: Path | None = None) -> None:
    if not ICTOOL.exists():
        raise FileNotFoundError(f"Apple Icon Composer ictool not found at {ICTOOL}")

    out_1024.parent.mkdir(parents=True, exist_ok=True)
    raw = out_1024.with_suffix(".raw.png")
    subprocess.run(
        [
            str(ICTOOL),
            str(icon_bundle),
            "--export-image",
            "--output-file", str(raw),
            "--platform", "macOS",
            "--rendition", "Default",
            "--width", "512",
            "--height", "512",
            "--scale", "2",
        ],
        check=True,
    )

    from PIL import Image
    im = Image.open(raw).convert("RGBA").resize((824, 824), Image.LANCZOS)
    canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    canvas.alpha_composite(im, (100, 100))
    canvas.save(out_1024)
    raw.unlink(missing_ok=True)

    if out_512 is not None:
        out_512.parent.mkdir(parents=True, exist_ok=True)
        canvas.resize((512, 512), Image.LANCZOS).save(out_512)


def main() -> int:
    icon_bundle = ROOT / "assets/AppIcon.icon"
    out_1024 = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "assets/icon-1024.png"
    out_512 = ROOT / "assets/icon.png"
    write_icon_bundle(icon_bundle)
    render_macos_icon(icon_bundle, out_1024, out_512)
    print(f"Rendered Apple Liquid Glass icon -> {out_1024} & {out_512}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
