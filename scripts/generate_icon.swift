import AppKit
import CoreGraphics
import Foundation

let fileManager = FileManager.default
let rootDir = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let assetsDir = rootDir.appendingPathComponent("OhMyTodo/Assets.xcassets", isDirectory: true)
let appIconDir = assetsDir.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let accentColorDir = assetsDir.appendingPathComponent("AccentColor.colorset", isDirectory: true)

try fileManager.createDirectory(at: appIconDir, withIntermediateDirectories: true)
try fileManager.createDirectory(at: accentColorDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS style squircle inset slightly so Dock shadows look balanced
    let inset = size * 0.08
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squirclePath = CGPath(
        roundedRect: rect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // Subtle drop shadow under icon body
    ctx.saveGState()
    if pixelSize >= 64 {
        ctx.setShadow(
            offset: CGSize(width: 0, height: -size * 0.015),
            blur: size * 0.03,
            color: NSColor.black.withAlphaComponent(0.22).cgColor
        )
    }
    ctx.addPath(squirclePath)
    ctx.setFillColor(NSColor(calibratedRed: 0.09, green: 0.44, blue: 0.96, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient fill clipped to squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let colors = [
        NSColor(calibratedRed: 0.22, green: 0.62, blue: 1.0, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.04, green: 0.36, blue: 0.90, alpha: 1.0).cgColor
    ] as CFArray
    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: size * 0.5, y: rect.maxY),
            end: CGPoint(x: size * 0.5, y: rect.minY),
            options: []
        )
    }

    // Soft top highlight rim
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
    ctx.setLineWidth(max(1.0, size * 0.015))
    ctx.addPath(squirclePath)
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp white checkmark
    let checkPath = CGMutablePath()
    checkPath.move(to: CGPoint(x: size * 0.28, y: size * 0.49))
    checkPath.addLine(to: CGPoint(x: size * 0.435, y: size * 0.335))
    checkPath.addLine(to: CGPoint(x: size * 0.725, y: size * 0.655))

    ctx.saveGState()
    if pixelSize >= 64 {
        ctx.setShadow(
            offset: CGSize(width: 0, height: -size * 0.012),
            blur: size * 0.025,
            color: NSColor.black.withAlphaComponent(0.18).cgColor
        )
    }
    ctx.addPath(checkPath)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(max(1.8, size * 0.105))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

struct IconSpec {
    let size: String
    let scale: String
    let pixels: Int
    let filename: String
}

let specs: [IconSpec] = [
    IconSpec(size: "16x16", scale: "1x", pixels: 16, filename: "icon_16x16.png"),
    IconSpec(size: "16x16", scale: "2x", pixels: 32, filename: "icon_16x16@2x.png"),
    IconSpec(size: "32x32", scale: "1x", pixels: 32, filename: "icon_32x32.png"),
    IconSpec(size: "32x32", scale: "2x", pixels: 64, filename: "icon_32x32@2x.png"),
    IconSpec(size: "128x128", scale: "1x", pixels: 128, filename: "icon_128x128.png"),
    IconSpec(size: "128x128", scale: "2x", pixels: 256, filename: "icon_128x128@2x.png"),
    IconSpec(size: "256x256", scale: "1x", pixels: 256, filename: "icon_256x256.png"),
    IconSpec(size: "256x256", scale: "2x", pixels: 512, filename: "icon_256x256@2x.png"),
    IconSpec(size: "512x512", scale: "1x", pixels: 512, filename: "icon_512x512.png"),
    IconSpec(size: "512x512", scale: "2x", pixels: 1024, filename: "icon_512x512@2x.png"),
]

for spec in specs {
    guard let data = renderIcon(pixelSize: spec.pixels) else {
        fatalError("Failed to render \(spec.filename)")
    }
    try data.write(to: appIconDir.appendingPathComponent(spec.filename), options: .atomic)
}

let imagesJSON = specs.map { spec in
    [
        "filename": spec.filename,
        "idiom": "mac",
        "scale": spec.scale,
        "size": spec.size,
    ]
}

let appIconContents: [String: Any] = [
    "images": imagesJSON,
    "info": [
        "author": "xcode",
        "version": 1,
    ],
]

let rootAssetsContents: [String: Any] = [
    "info": [
        "author": "xcode",
        "version": 1,
    ],
]

let accentColorContents: [String: Any] = [
    "colors": [
        [
            "color": [
                "color-space": "srgb",
                "components": [
                    "alpha": "1.000",
                    "blue": "0.960",
                    "green": "0.480",
                    "red": "0.080",
                ],
            ],
            "idiom": "universal",
        ],
    ],
    "info": [
        "author": "xcode",
        "version": 1,
    ],
]

func writeJSON(_ object: Any, to url: URL) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: url, options: .atomic)
}

try writeJSON(appIconContents, to: appIconDir.appendingPathComponent("Contents.json"))
try writeJSON(rootAssetsContents, to: assetsDir.appendingPathComponent("Contents.json"))
try writeJSON(accentColorContents, to: accentColorDir.appendingPathComponent("Contents.json"))

print("Generated AppIcon and AccentColor assets in \(assetsDir.path)")
