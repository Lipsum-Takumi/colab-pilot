#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "1. Building release binary..."
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/ColabPilot"

BUILD_APP_DIR="$ROOT_DIR/dist/ColabPilot.app"
rm -rf "$BUILD_APP_DIR"
mkdir -p "$BUILD_APP_DIR/Contents/MacOS"
mkdir -p "$BUILD_APP_DIR/Contents/Resources"

echo "2. Generating Retina AppIcon.icns..."
ICONSET_DIR="$ROOT_DIR/dist/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" << 'SWIFT_ICON'
import AppKit
import Foundation

let outDir = CommandLine.arguments[1]
let sizes: [(String, CGFloat)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(px),
        pixelsHigh: Int(px),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let pad = px * 0.095
    let rect = NSRect(x: pad, y: pad, width: px - pad * 2, height: px - pad * 2)
    let radius = rect.width * 0.225
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    let grad = NSGradient(colors: [
        NSColor(srgbRed: 0.145, green: 0.165, blue: 0.192, alpha: 1.0),
        NSColor(srgbRed: 0.082, green: 0.090, blue: 0.106, alpha: 1.0)
    ])!
    grad.draw(in: bgPath, angle: -90)

    NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1.0, px * 0.012)
    bgPath.stroke()

    // Inner minimalist GPU / node glyph
    let innerSize = rect.width * 0.44
    let innerRect = NSRect(
        x: rect.midX - innerSize / 2,
        y: rect.midY - innerSize / 2,
        width: innerSize,
        height: innerSize
    )
    let innerPath = NSBezierPath(roundedRect: innerRect, xRadius: innerSize * 0.22, yRadius: innerSize * 0.22)
    NSColor(srgbRed: 0.96, green: 0.96, blue: 0.95, alpha: 0.94).setStroke()
    innerPath.lineWidth = max(1.2, px * 0.036)
    innerPath.stroke()

    // Core dot (active compute core)
    let dotSize = innerSize * 0.34
    let dotRect = NSRect(
        x: rect.midX - dotSize / 2,
        y: rect.midY - dotSize / 2,
        width: dotSize,
        height: dotSize
    )
    let dotPath = NSBezierPath(ovalIn: dotRect)
    NSColor(srgbRed: 0.48, green: 0.67, blue: 0.80, alpha: 1.0).setFill()
    dotPath.fill()

    // Subtle connector pins on 4 sides
    let pinLen = rect.width * 0.075
    let pinGap = rect.width * 0.035
    let pinWidth = max(1.0, px * 0.032)
    let offsets: [CGFloat] = [-innerSize * 0.22, innerSize * 0.22]
    NSColor(srgbRed: 0.96, green: 0.96, blue: 0.95, alpha: 0.82).setStroke()

    for off in offsets {
        // Top & Bottom
        for ySign in [-1.0, 1.0] {
            let p = NSBezierPath()
            p.lineCapStyle = .round
            p.lineWidth = pinWidth
            let startY = rect.midY + CGFloat(ySign) * (innerSize / 2 + pinGap)
            let endY = startY + CGFloat(ySign) * pinLen
            p.move(to: NSPoint(x: rect.midX + off, y: startY))
            p.line(to: NSPoint(x: rect.midX + off, y: endY))
            p.stroke()
        }
        // Left & Right
        for xSign in [-1.0, 1.0] {
            let p = NSBezierPath()
            p.lineCapStyle = .round
            p.lineWidth = pinWidth
            let startX = rect.midX + CGFloat(xSign) * (innerSize / 2 + pinGap)
            let endX = startX + CGFloat(xSign) * pinLen
            p.move(to: NSPoint(x: startX, y: rect.midY + off))
            p.line(to: NSPoint(x: endX, y: rect.midY + off))
            p.stroke()
        }
    }

    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
}
SWIFT_ICON

iconutil -c icns "$ICONSET_DIR" -o "$BUILD_APP_DIR/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "3. Writing Info.plist & copying executable..."
cp "$BIN_PATH" "$BUILD_APP_DIR/Contents/MacOS/ColabPilot"
chmod +x "$BUILD_APP_DIR/Contents/MacOS/ColabPilot"

cat << 'PLIST' > "$BUILD_APP_DIR/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>Colab Pilot</string>
    <key>CFBundleExecutable</key>
    <string>ColabPilot</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.takumi.colabpilot</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Colab Pilot</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
</dict>
</plist>
PLIST

echo "4. Ad-hoc signing & installing to /Applications/ColabPilot.app..."
codesign --force --deep --sign - "$BUILD_APP_DIR"
rm -rf "/Applications/ColabPilot.app"
cp -R "$BUILD_APP_DIR" "/Applications/ColabPilot.app"
echo "Done! Installed at /Applications/ColabPilot.app"
du -sh "/Applications/ColabPilot.app"
