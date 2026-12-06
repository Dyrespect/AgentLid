#!/usr/bin/env python3
"""AgentLid native macOS 26/27 Liquid Glass icon generator using SF Symbols + Apple Icon Composer (ictool).

Design: Apple first-party macOS utility glass tile (platinum silver / dark obsidian) +
brushed Midnight aluminum MacBook with deep OLED screen glow + Apple Intelligence
iridescent prism infinity loop (continuous autonomous Agent).

Generates:
  - assets/AppIcon.icon/        (layered Apple Icon Composer document with Light/Dark/Tinted)
  - assets/icon-1024.png        (1024px Apple-rendered macOS squircle icon for .icns bundling)
  - assets/icon.png             (512px Apple-rendered macOS squircle icon for README)
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ICTOOL = Path("/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool")

BG_LIGHT = ("#FAFBFD", "#E3E9F3")
BG_DARK = ("#232936", "#11151E")

SWIFT_RENDER = r'''
import AppKit
import CoreGraphics

func col(_ hex: String, _ a: CGFloat = 1.0) -> NSColor {
    let v = Int(hex.dropFirst(), radix: 16)!
    return NSColor(srgbRed: CGFloat((v >> 16) & 255)/255,
                   green: CGFloat((v >> 8) & 255)/255,
                   blue: CGFloat(v & 255)/255, alpha: a)
}

func renderBitmap(size: Int = 1024, draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.clear(CGRect(x: 0, y: 0, width: size, height: size))
    draw(ctx.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func savePNG(_ rep: NSBitmapImageRep, to path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func symbolMask(_ name: String, pointSize: CGFloat, weight: NSFont.Weight, dy: CGFloat, palette: [NSColor]) -> CGImage {
    let rep = renderBitmap { _ in
        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(.init(paletteColors: palette))
        if let base = NSImage(systemSymbolName: name, accessibilityDescription: nil),
           let img = base.withSymbolConfiguration(cfg) {
            let s = img.size
            img.draw(in: NSRect(x: (1024 - s.width)/2, y: (1024 - s.height)/2 + dy, width: s.width, height: s.height))
        }
    }
    return rep.cgImage!
}

func drawLinearGradient(_ cg: CGContext, colors: [NSColor], locations: [CGFloat], start: CGPoint, end: CGPoint) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let cfColors = colors.map { $0.cgColor } as CFArray
    let grad = CGGradient(colorsSpace: cs, colors: cfColors, locations: locations)!
    cg.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func drawRadialGlow(_ cg: CGContext, center: CGPoint, radius: CGFloat, inner: NSColor, outer: NSColor) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let cfColors = [inner.cgColor, outer.cgColor] as CFArray
    let grad = CGGradient(colorsSpace: cs, colors: cfColors, locations: [0, 1])!
    cg.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

let dir = CommandLine.arguments[1]
let full = CGRect(x: 0, y: 0, width: 1024, height: 1024)

// 1. Brushed Midnight aluminum MacBook + deep OLED glass screen with subtle prism glow
let bezelMask = symbolMask("macbook.gen2", pointSize: 510, weight: .medium, dy: -14, palette: [.white, .clear])
let screenMask = symbolMask("macbook.gen2", pointSize: 510, weight: .medium, dy: -14, palette: [.clear, .white])

let macbookRep = renderBitmap { cg in
    cg.saveGState()
    cg.clip(to: full, mask: screenMask)
    drawLinearGradient(cg,
        colors: [col("#1B243B"), col("#0D1323"), col("#090D18")],
        locations: [0.0, 0.55, 1.0],
        start: CGPoint(x: 512, y: 740),
        end: CGPoint(x: 512, y: 340))
    drawRadialGlow(cg, center: CGPoint(x: 512, y: 505), radius: 225,
                   inner: col("#A855F7", 0.30), outer: col("#A855F7", 0))
    drawRadialGlow(cg, center: CGPoint(x: 472, y: 545), radius: 150,
                   inner: col("#38BDF8", 0.24), outer: col("#38BDF8", 0))
    drawLinearGradient(cg,
        colors: [NSColor.white.withAlphaComponent(0.11), NSColor.white.withAlphaComponent(0.0)],
        locations: [0.0, 1.0],
        start: CGPoint(x: 260, y: 720),
        end: CGPoint(x: 580, y: 460))
    cg.restoreGState()

    cg.saveGState()
    cg.clip(to: full, mask: bezelMask)
    drawLinearGradient(cg,
        colors: [col("#4A566E"), col("#2A3346"), col("#1B2230"), col("#2E374B")],
        locations: [0.0, 0.45, 0.85, 1.0],
        start: CGPoint(x: 512, y: 760),
        end: CGPoint(x: 512, y: 290))
    cg.restoreGState()
}
savePNG(macbookRep, to: "\(dir)/macbook-prism.png")

// 2. Apple Intelligence iridescent prism infinity emblem (continuous autonomous Agent)
let infinityMask = symbolMask("infinity", pointSize: 168, weight: .semibold, dy: -10, palette: [.white])

let infinityRep = renderBitmap { cg in
    cg.saveGState()
    cg.clip(to: full, mask: infinityMask)
    drawLinearGradient(cg,
        colors: [col("#7DD3FC"), col("#A78BFA"), col("#F472B6"), col("#FBBF24")],
        locations: [0.0, 0.35, 0.70, 1.0],
        start: CGPoint(x: 370, y: 600),
        end: CGPoint(x: 650, y: 410))
    drawRadialGlow(cg, center: CGPoint(x: 460, y: 560), radius: 150,
                   inner: NSColor.white.withAlphaComponent(0.32),
                   outer: NSColor.white.withAlphaComponent(0))
    cg.restoreGState()
}
savePNG(infinityRep, to: "\(dir)/sym-infinity.png")
'''


def rgb(hex_color: str) -> str:
    h = hex_color.lstrip("#")
    return "srgb:" + ",".join(f"{int(h[i:i + 2], 16) / 255:.5f}" for i in (0, 2, 4)) + ",1.00000"


def write_icon_bundle(dst: Path) -> None:
    if dst.exists():
        shutil.rmtree(dst)
    assets_dir = dst / "Assets"
    assets_dir.mkdir(parents=True)

    with tempfile.TemporaryDirectory() as td:
        swift_file = Path(td) / "render.swift"
        swift_file.write_text(SWIFT_RENDER, encoding="utf-8")
        env = dict(os.environ)
        if Path("/Applications/Xcode.app/Contents/Developer").is_dir():
            env["DEVELOPER_DIR"] = "/Applications/Xcode.app/Contents/Developer"
        env["CLANG_MODULE_CACHE_PATH"] = env.get("CLANG_MODULE_CACHE_PATH", "/tmp/agentlid-clang-cache")
        subprocess.run(
            ["swift", "-module-cache-path", env["CLANG_MODULE_CACHE_PATH"], str(swift_file), str(assets_dir)],
            check=True,
            env=env,
        )

    tinted_white = [{"value": "automatic"}, {"appearance": "tinted", "value": {"solid": rgb("#FFFFFF")}}]
    doc = {
        "fill-specializations": [
            {"value": {"linear-gradient": [rgb(BG_LIGHT[0]), rgb(BG_LIGHT[1])]}},
            {"appearance": "dark", "value": {"linear-gradient": [rgb(BG_DARK[0]), rgb(BG_DARK[1])]}},
        ],
        "groups": [
            {
                "name": "2 agent",
                "layers": [{"name": "agent", "image-name": "sym-infinity.png", "glass": True, "fill-specializations": tinted_white}],
                "shadow": {"kind": "neutral", "opacity": 0.14},
                "translucency": {"enabled": False, "value": 0},
            },
            {
                "name": "1 macbook",
                "layers": [{"name": "macbook", "image-name": "macbook-prism.png", "glass": True, "fill-specializations": tinted_white}],
                "shadow": {"kind": "neutral", "opacity": 0.34},
                "translucency": {"enabled": False, "value": 0},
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
    print(f"Rendered Apple Utility icon -> {out_1024} & {out_512}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
