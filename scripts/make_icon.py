#!/usr/bin/env python3
"""AgentLid native macOS 26/27 Liquid Glass icon generator using Apple's Icon Composer (ictool).

Design: "Awake Eclipse" — a luminous solar-amber orb partially covered by a translucent
frosted-slate Liquid Glass lid disc, symbolizing an AI agent staying brightly alive
beneath a closed MacBook lid.

Generates:
  - assets/AppIcon.icon/        (layered Apple Icon Composer document)
  - assets/icon-1024.png        (1024px Apple-rendered macOS squircle icon for .icns bundling)
  - assets/icon.png             (512px Apple-rendered macOS squircle icon for README)
"""
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ICTOOL = Path("/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool")

BG_LIGHT = ("#243256", "#0E1529")
BG_DARK = ("#161E34", "#080C17")

SVG_HEAD = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'


def rgb(hex_color: str) -> str:
    h = hex_color.lstrip("#")
    return "srgb:" + ",".join(f"{int(h[i:i + 2], 16) / 255:.5f}" for i in (0, 2, 4)) + ",1.00000"


def halo_svg() -> str:
    return (
        f'{SVG_HEAD}'
        '<defs>'
        '<radialGradient id="halo" cx="50%" cy="46%" r="42%">'
        '<stop offset="0%" stop-color="#FFB732" stop-opacity="0.65"/>'
        '<stop offset="100%" stop-color="#FF7A00" stop-opacity="0"/>'
        '</radialGradient>'
        '</defs>'
        '<circle cx="512" cy="480" r="420" fill="url(#halo)"/>'
        '</svg>\n'
    )


def sun_svg() -> str:
    return (
        f'{SVG_HEAD}'
        '<defs>'
        '<linearGradient id="sun" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0%" stop-color="#FFD15C"/>'
        '<stop offset="100%" stop-color="#FF7A00"/>'
        '</linearGradient>'
        '</defs>'
        '<circle cx="512" cy="460" r="250" fill="url(#sun)"/>'
        '</svg>\n'
    )


def lid_svg() -> str:
    return f'{SVG_HEAD}<circle cx="512" cy="568" r="248" fill="#1F2B47"/></svg>\n'


def write_icon_bundle(dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    (dst / "Assets").mkdir(parents=True)
    (dst / "Assets/1-halo.svg").write_text(halo_svg(), encoding="utf-8")
    (dst / "Assets/2-sun.svg").write_text(sun_svg(), encoding="utf-8")
    (dst / "Assets/3-lid.svg").write_text(lid_svg(), encoding="utf-8")

    tinted_white = [{"value": "automatic"}, {"appearance": "tinted", "value": {"solid": rgb("#FFFFFF")}}]
    doc = {
        "fill-specializations": [
            {"value": {"linear-gradient": [rgb(BG_LIGHT[0]), rgb(BG_LIGHT[1])]}},
            {"appearance": "dark", "value": {"linear-gradient": [rgb(BG_DARK[0]), rgb(BG_DARK[1])]}},
        ],
        "groups": [
            {
                "name": "3 lid",
                "layers": [{"name": "lid", "image-name": "3-lid.svg", "glass": True, "fill-specializations": tinted_white}],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": True, "value": 0.55},
            },
            {
                "name": "2 sun",
                "layers": [{"name": "sun", "image-name": "2-sun.svg", "glass": True, "fill-specializations": tinted_white}],
                "shadow": {"kind": "neutral", "opacity": 0.35},
                "translucency": {"enabled": False, "value": 0},
            },
            {
                "name": "1 halo",
                "layers": [{
                    "name": "halo",
                    "image-name": "1-halo.svg",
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
    print(f"Rendered Awake Eclipse icon -> {out_1024} & {out_512}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
