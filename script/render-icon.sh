#!/bin/bash
# Renders Design/icon/*.svg into the Icon Composer file (App/Resources/AppIcon.icon) and a preview PNG.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 "$ROOT/Design/icon/make-icon.py" >/dev/null
OUT="$ROOT/App/Resources/AppIcon.icon/Assets"
mkdir -p "$OUT"
cat > "${TMPDIR:-/tmp}/farscreen-render.swift" <<'SWIFT'
import AppKit
let args = CommandLine.arguments
let src = URL(fileURLWithPath: args[1]), dst = URL(fileURLWithPath: args[2]), size = Int(args[3])!
guard let image = NSImage(contentsOf: src) else { fatalError("can't read \(src.path)") }
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: size, height: size)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: dst)
SWIFT
swiftc -O -o "${TMPDIR:-/tmp}/farscreen-render" "${TMPDIR:-/tmp}/farscreen-render.swift" 2>/dev/null
R="${TMPDIR:-/tmp}/farscreen-render"
"$R" "$ROOT/Design/icon/farscreen-dawn.svg" "$OUT/light.png" 1024
"$R" "$ROOT/Design/icon/farscreen-night.svg" "$OUT/dark.png" 1024
"$R" "$ROOT/Design/icon/farscreen-tinted.svg" "$OUT/tinted.png" 1024
"$R" "$ROOT/Design/icon/farscreen-night.svg" "$ROOT/Design/icon/preview-night.png" 512
"$R" "$ROOT/Design/icon/farscreen-dawn.svg" "$ROOT/Design/icon/preview-dawn.png" 512
cat > "$ROOT/App/Resources/AppIcon.icon/icon.json" <<'JSON'
{
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "image-name-specializations" : [
            { "value" : "light.png" },
            { "appearance" : "dark", "value" : "dark.png" },
            { "appearance" : "tinted", "value" : "tinted.png" }
          ],
          "name" : "Lit window"
        }
      ],
      "shadow" : { "kind" : "none", "opacity" : 0 },
      "specular" : false,
      "translucency" : { "enabled" : false, "value" : 0 }
    }
  ],
  "supported-platforms" : {
    "squares" : [ "macOS" ]
  }
}
JSON
echo "Icon rendered."
