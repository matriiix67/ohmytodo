import AppKit
import CoreGraphics
import Foundation

let fileManager = FileManager.default
let rootDir = URL(fileURLWithPath: fileManager.currentDirectoryPath)

// macOS asset catalog
let macAssetsDir = rootDir.appendingPathComponent("OhMyTodo/Assets.xcassets", isDirectory: true)
let macAppIconDir = macAssetsDir.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let macAccentColorDir = macAssetsDir.appendingPathComponent("AccentColor.colorset", isDirectory: true)

// iOS asset catalog
let iosAssetsDir = rootDir.appendingPathComponent("OhMyTodoIOS/Assets.xcassets", isDirectory: true)
let iosAppIconDir = iosAssetsDir.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let iosAccentColorDir = iosAssetsDir.appendingPathComponent("AccentColor.colorset", isDirectory: true)

for dir in [macAppIconDir, macAccentColorDir, iosAppIconDir, iosAccentColorDir] {
    try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
}

func renderIcon(pixelSize: Int, fullBleed: Bool) -> Data? {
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

    let rect: CGRect
    let bodyPath: CGPath
    if fullBleed {
        rect = CGRect(x: 0, y: 0, width: size, height: size)
        bodyPath = CGPath(rect: rect, transform: nil)
    } else {
        // macOS style squircle inset slightly so Dock shadows look balanced
        let inset = size * 0.08
        rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
        let cornerRadius = rect.width * 0.225
        bodyPath = CGPath(
            roundedRect: rect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
    }

    // Subtle drop shadow under macOS icon body
    ctx.saveGState()
    if !fullBleed && pixelSize >= 64 {
        ctx.setShadow(
            offset: CGSize(width: 0, height: -size * 0.015),
            blur: size * 0.03,
            color: NSColor.black.withAlphaComponent(0.22).cgColor
        )
    }
    ctx.addPath(bodyPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.09, green: 0.44, blue: 0.96, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient fill clipped to body
    ctx.saveGState()
    ctx.addPath(bodyPath)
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

    if !fullBleed {
        // Soft top highlight rim on macOS squircle
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
        ctx.setLineWidth(max(1.0, size * 0.015))
        ctx.addPath(bodyPath)
        ctx.strokePath()
    }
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

    if fullBleed, let cgImage = rep.cgImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        if let opaqueCtx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) {
            opaqueCtx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
            if let opaqueImage = opaqueCtx.makeImage() {
                let opaqueRep = NSBitmapImageRep(cgImage: opaqueImage)
                return opaqueRep.representation(using: .png, properties: [:])
            }
        }
    }

    return rep.representation(using: .png, properties: [:])
}

struct IconSpec {
    let size: String
    let scale: String
    let pixels: Int
    let filename: String
}

let macSpecs: [IconSpec] = [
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

for spec in macSpecs {
    guard let data = renderIcon(pixelSize: spec.pixels, fullBleed: false) else {
        fatalError("Failed to render \(spec.filename)")
    }
    try data.write(to: macAppIconDir.appendingPathComponent(spec.filename), options: .atomic)
}

guard let iosIconData = renderIcon(pixelSize: 1024, fullBleed: true) else {
    fatalError("Failed to render iOS 1024px AppIcon")
}
try iosIconData.write(to: iosAppIconDir.appendingPathComponent("icon_ios_1024.png"), options: .atomic)

let macImagesJSON = macSpecs.map { spec in
    [
        "filename": spec.filename,
        "idiom": "mac",
        "scale": spec.scale,
        "size": spec.size,
    ]
}

let macAppIconContents: [String: Any] = [
    "images": macImagesJSON,
    "info": [
        "author": "xcode",
        "version": 1,
    ],
]

let iosAppIconContents: [String: Any] = [
    "images": [
        [
            "filename": "icon_ios_1024.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024",
        ],
    ],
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

try writeJSON(macAppIconContents, to: macAppIconDir.appendingPathComponent("Contents.json"))
try writeJSON(rootAssetsContents, to: macAssetsDir.appendingPathComponent("Contents.json"))
try writeJSON(accentColorContents, to: macAccentColorDir.appendingPathComponent("Contents.json"))

try writeJSON(iosAppIconContents, to: iosAppIconDir.appendingPathComponent("Contents.json"))
try writeJSON(rootAssetsContents, to: iosAssetsDir.appendingPathComponent("Contents.json"))
try writeJSON(accentColorContents, to: iosAccentColorDir.appendingPathComponent("Contents.json"))

print("Generated macOS and iOS AppIcon and AccentColor assets")
