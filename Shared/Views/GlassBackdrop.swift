#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import SwiftUI

enum HapticFeedback {
    enum Style {
        case generic
        case alignment
        case levelChange
    }

    #if os(iOS)
    @MainActor private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    @MainActor private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    @MainActor private static let selectionGenerator = UISelectionFeedbackGenerator()
    #endif

    @MainActor
    static func perform(_ style: Style = .generic) {
        guard !RuntimeEnvironment.isRunningTests else { return }
        #if os(macOS)
        let pattern: NSHapticFeedbackManager.FeedbackPattern = switch style {
        case .generic: .generic
        case .alignment: .alignment
        case .levelChange: .levelChange
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .default)
        #elseif os(iOS)
        switch style {
        case .generic:
            mediumImpact.impactOccurred()
        case .alignment:
            selectionGenerator.selectionChanged()
        case .levelChange:
            lightImpact.impactOccurred()
        }
        #endif
    }
}

struct AmbientGlassBackdrop: View, Equatable {
    var accentTheme: AccentTheme = .blue
    var style: GlassBackdropStyle = .vivid
    var showBaseCanvas: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.accentTheme == rhs.accentTheme
            && lhs.style == rhs.style
            && lhs.showBaseCanvas == rhs.showBaseCanvas
    }

    private var accentColor: Color {
        accentTheme.color
    }

    var body: some View {
        #if os(iOS)
        Image(
            uiImage: IOSBackdropCache.image(
                accentTheme: accentTheme,
                style: style,
                isDark: colorScheme == .dark,
                showBaseCanvas: showBaseCanvas
            )
        )
        .resizable()
        .interpolation(.medium)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        #else
        ZStack {
            if style == .frosted {
                Rectangle()
                    .fill(.regularMaterial)
            }

            if style != .subtle {
                Image(
                    nsImage: MacBackdropCache.image(
                        accentTheme: accentTheme,
                        style: style,
                        isDark: colorScheme == .dark
                    )
                )
                .resizable()
                .interpolation(.medium)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        #endif
    }
}

#if os(macOS)
@MainActor
enum MacBackdropCache {
    private struct Key: Hashable {
        let accentTheme: AccentTheme
        let style: GlassBackdropStyle
        let isDark: Bool
    }

    private static var cache: [Key: NSImage] = [:]

    static func image(
        accentTheme: AccentTheme,
        style: GlassBackdropStyle,
        isDark: Bool
    ) -> NSImage {
        let key = Key(accentTheme: accentTheme, style: style, isDark: isDark)
        if let existing = cache[key] {
            return existing
        }

        let width = 240
        let height = 320
        let size = NSSize(width: width, height: height)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ),
        let graphicsContext = NSGraphicsContext(bitmapImageRep: rep) else {
            return NSImage(size: size)
        }

        let drawBlock = {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphicsContext
            defer { NSGraphicsContext.restoreGraphicsState() }

            let ctx = graphicsContext.cgContext
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let w = CGFloat(width)
            let h = CGFloat(height)
            ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))

            guard style != .subtle else { return }

            let primaryAlpha: CGFloat = switch (style, isDark) {
            case (.vivid, true): 0.20
            case (.vivid, false): 0.13
            case (.frosted, true): 0.11
            case (.frosted, false): 0.07
            case (.subtle, _): 0.0
            }
            let secondaryAlpha: CGFloat = switch (style, isDark) {
            case (.vivid, true): 0.14
            case (.vivid, false): 0.09
            case (.frosted, true): 0.07
            case (.frosted, false): 0.045
            case (.subtle, _): 0.0
            }

            let primaryColor = (NSColor(accentTheme.color).usingColorSpace(.sRGB) ?? .systemBlue)
                .withAlphaComponent(primaryAlpha)
            let secondaryColor = (NSColor(accentTheme.secondaryGlowColor).usingColorSpace(.sRGB) ?? .systemCyan)
                .withAlphaComponent(secondaryAlpha)
            let tertiaryColor = (NSColor(accentTheme.tertiaryGlowColor).usingColorSpace(.sRGB) ?? .systemIndigo)
                .withAlphaComponent(secondaryAlpha)

            drawRadialGlow(
                in: ctx,
                colorSpace: colorSpace,
                color: primaryColor,
                center: CGPoint(x: w * 0.22, y: h * 0.80),
                radius: max(w, 320) * 0.85 * 0.5
            )
            drawRadialGlow(
                in: ctx,
                colorSpace: colorSpace,
                color: secondaryColor,
                center: CGPoint(x: w * 0.82, y: h * 0.32),
                radius: max(w, 300) * 0.78 * 0.5
            )
            drawRadialGlow(
                in: ctx,
                colorSpace: colorSpace,
                color: tertiaryColor,
                center: CGPoint(x: w * 0.28, y: h * 0.14),
                radius: max(w, 280) * 0.72 * 0.5
            )
        }

        if let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua) {
            appearance.performAsCurrentDrawingAppearance(drawBlock)
        } else {
            drawBlock()
        }

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        cache[key] = image
        return image
    }

    private static func drawRadialGlow(
        in ctx: CGContext,
        colorSpace: CGColorSpace,
        color: NSColor,
        center: CGPoint,
        radius: CGFloat
    ) {
        let clear = color.withAlphaComponent(0.0).cgColor
        guard let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [color.cgColor, clear] as CFArray,
            locations: [0.0, 1.0]
        ) else {
            return
        }
        ctx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 6,
            endCenter: center,
            endRadius: radius,
            options: [.drawsBeforeStartLocation]
        )
    }
}
#endif

#if os(iOS)
@MainActor
private enum IOSBackdropCache {
    private struct Key: Hashable {
        let accentTheme: AccentTheme
        let style: GlassBackdropStyle
        let isDark: Bool
        let showBaseCanvas: Bool
    }

    private static var cache: [Key: UIImage] = [:]

    static func image(
        accentTheme: AccentTheme,
        style: GlassBackdropStyle,
        isDark: Bool,
        showBaseCanvas: Bool
    ) -> UIImage {
        let key = Key(
            accentTheme: accentTheme,
            style: style,
            isDark: isDark,
            showBaseCanvas: showBaseCanvas
        )
        if let existing = cache[key] {
            return existing
        }

        let size = CGSize(width: 200, height: 420)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = showBaseCanvas

        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
            let ctx = rendererContext.cgContext
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
            let w = size.width
            let h = size.height

            let primaryAccent = UIColor(accentTheme.color).resolvedColor(with: traits)
            let secondaryAccent = UIColor(accentTheme.secondaryGlowColor).resolvedColor(with: traits)
            let tertiaryAccent = UIColor(accentTheme.tertiaryGlowColor).resolvedColor(with: traits)

            if showBaseCanvas {
                let topColor: UIColor
                let midColor: UIColor
                let bottomColor: UIColor

                if isDark {
                    topColor = UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1.0)
                    midColor = UIColor(red: 0.07, green: 0.08, blue: 0.12, alpha: 1.0)
                    bottomColor = .black
                } else {
                    topColor = UIColor.systemGroupedBackground.resolvedColor(with: traits)
                    midColor = topColor
                    bottomColor = UIColor.secondarySystemGroupedBackground.resolvedColor(with: traits)
                }

                if let baseGradient = CGGradient(
                    colorsSpace: colorSpace,
                    colors: [topColor.cgColor, midColor.cgColor, bottomColor.cgColor] as CFArray,
                    locations: [0.0, 0.5, 1.0]
                ) {
                    ctx.drawLinearGradient(
                        baseGradient,
                        start: .zero,
                        end: CGPoint(x: w, y: h),
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                    )
                }

                let tintStart = primaryAccent.withAlphaComponent(isDark ? 0.10 : 0.06).cgColor
                let tintMid = secondaryAccent.withAlphaComponent(isDark ? 0.06 : 0.05).cgColor
                let tintEnd = UIColor.clear.cgColor
                if let tintGradient = CGGradient(
                    colorsSpace: colorSpace,
                    colors: [tintStart, tintMid, tintEnd] as CFArray,
                    locations: [0.0, 0.5, 1.0]
                ) {
                    ctx.drawLinearGradient(
                        tintGradient,
                        start: .zero,
                        end: CGPoint(x: w, y: h),
                        options: []
                    )
                }
            }

            if style == .frosted {
                let veil = isDark
                    ? UIColor(white: 0.12, alpha: 0.24)
                    : UIColor(white: 0.98, alpha: 0.28)
                ctx.setFillColor(veil.cgColor)
                ctx.fill(CGRect(origin: .zero, size: size))
            }

            if style != .subtle {
                let primaryAlpha: CGFloat = switch (style, isDark) {
                case (.vivid, true): 0.30
                case (.vivid, false): 0.24
                case (.frosted, true): 0.18
                case (.frosted, false): 0.14
                case (.subtle, _): 0.0
                }
                let secondaryAlpha: CGFloat = switch (style, isDark) {
                case (.vivid, true): 0.22
                case (.vivid, false): 0.16
                case (.frosted, true): 0.12
                case (.frosted, false): 0.09
                case (.subtle, _): 0.0
                }

                drawRadialGlow(
                    in: ctx,
                    colorSpace: colorSpace,
                    color: primaryAccent.withAlphaComponent(primaryAlpha),
                    center: CGPoint(x: w * 0.22, y: h * 0.20),
                    radius: w * 0.85 * 0.5
                )
                drawRadialGlow(
                    in: ctx,
                    colorSpace: colorSpace,
                    color: secondaryAccent.withAlphaComponent(secondaryAlpha),
                    center: CGPoint(x: w * 0.82, y: h * 0.68),
                    radius: w * 0.78 * 0.5
                )
                drawRadialGlow(
                    in: ctx,
                    colorSpace: colorSpace,
                    color: tertiaryAccent.withAlphaComponent(secondaryAlpha),
                    center: CGPoint(x: w * 0.28, y: h * 0.86),
                    radius: w * 0.72 * 0.5
                )
            }
        }

        cache[key] = rendered
        return rendered
    }

    private static func drawRadialGlow(
        in ctx: CGContext,
        colorSpace: CGColorSpace,
        color: UIColor,
        center: CGPoint,
        radius: CGFloat
    ) {
        let clear = color.withAlphaComponent(0.0).cgColor
        guard let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [color.cgColor, clear] as CFArray,
            locations: [0.0, 1.0]
        ) else {
            return
        }
        ctx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 4,
            endCenter: center,
            endRadius: radius,
            options: [.drawsBeforeStartLocation]
        )
    }
}
#endif

struct GlassCardSurface: ViewModifier {
    let isHovering: Bool
    let isSelected: Bool
    let isOverdue: Bool
    var isDueToday: Bool = false
    let isCompleted: Bool
    var accentColor: Color = AccentTheme.blue.color

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        #if os(iOS)
        let shadowRadius: CGFloat = 4
        let shadowY: CGFloat = 1.5
        #else
        let shadowRadius: CGFloat = isHovering ? 12 : 6
        let shadowY: CGFloat = isHovering ? 5 : 2
        #endif

        content
            .background {
                shape
                    .fill(resolvedCardFillColor)
                    .shadow(
                        color: Color.black.opacity(shadowOpacity),
                        radius: shadowRadius,
                        x: 0,
                        y: shadowY
                    )
            }
            .overlay(alignment: .leading) {
                if !isCompleted && (isOverdue || isDueToday) {
                    Capsule(style: .continuous)
                        .fill(isOverdue ? Color.red.opacity(0.85) : Color.orange.opacity(0.80))
                        .frame(width: 3, height: 22)
                        .padding(.leading, 5)
                }
            }
            .overlay {
                shape.strokeBorder(borderGradient, lineWidth: isSelected ? 1.15 : 0.85)
            }
    }

    private var resolvedCardFillColor: Color {
        let base = cardFillColor
        if isOverdue && !isCompleted {
            return Self.sourceOver(base: base, overlay: .red, overlayAlpha: colorScheme == .dark ? 0.10 : 0.055)
        }
        if isSelected {
            return Self.sourceOver(base: base, overlay: accentColor, overlayAlpha: colorScheme == .dark ? 0.16 : 0.085)
        }
        return base
    }

    private static func sourceOver(base: Color, overlay: Color, overlayAlpha: Double) -> Color {
        #if os(iOS)
        let baseUI = UIColor(base)
        let overUI = UIColor(overlay)
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        var or_: CGFloat = 0, og: CGFloat = 0, ob: CGFloat = 0, oa: CGFloat = 0
        guard baseUI.getRed(&br, green: &bg, blue: &bb, alpha: &ba),
              overUI.getRed(&or_, green: &og, blue: &ob, alpha: &oa) else {
            return base
        }
        #else
        guard let baseNS = NSColor(base).usingColorSpace(.sRGB),
              let overNS = NSColor(overlay).usingColorSpace(.sRGB) else {
            return base
        }
        let br = baseNS.redComponent, bg = baseNS.greenComponent, bb = baseNS.blueComponent, ba = baseNS.alphaComponent
        let or_ = overNS.redComponent, og = overNS.greenComponent, ob = overNS.blueComponent
        #endif
        let a = CGFloat(overlayAlpha)
        let outA = a + ba * (1 - a)
        guard outA > 0 else { return .clear }
        let r = (or_ * a + br * ba * (1 - a)) / outA
        let g = (og * a + bg * ba * (1 - a)) / outA
        let b = (ob * a + bb * ba * (1 - a)) / outA
        return Color(red: r, green: g, blue: b, opacity: outA)
    }

    private var cardFillColor: Color {
        if colorScheme == .dark {
            if isCompleted {
                return Color.white.opacity(0.055)
            }
            return Color.white.opacity(isHovering ? 0.14 : 0.095)
        } else {
            if isCompleted {
                return Color.white.opacity(0.50)
            }
            return Color.white.opacity(isHovering ? 0.88 : 0.78)
        }
    }

    private var shadowOpacity: Double {
        if isCompleted {
            return colorScheme == .dark ? 0.14 : 0.03
        }
        if isHovering {
            return colorScheme == .dark ? 0.30 : 0.08
        }
        return colorScheme == .dark ? 0.20 : 0.045
    }

    private var borderGradient: LinearGradient {
        if isSelected {
            return LinearGradient(
                colors: [
                    accentColor.opacity(0.68),
                    accentColor.opacity(0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if isOverdue && !isCompleted {
            return LinearGradient(
                colors: [
                    Color.red.opacity(colorScheme == .dark ? 0.45 : 0.32),
                    Color.red.opacity(0.10)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        let topColor: Color = colorScheme == .dark
            ? Color.white.opacity(isHovering ? 0.28 : 0.16)
            : Color.white.opacity(0.90)
        let bottomColor: Color = colorScheme == .dark
            ? Color.white.opacity(0.05)
            : Color.black.opacity(isHovering ? 0.09 : 0.06)
        return LinearGradient(
            colors: [topColor, bottomColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

extension View {
    func glassCardSurface(
        isHovering: Bool,
        isSelected: Bool,
        isOverdue: Bool,
        isDueToday: Bool = false,
        isCompleted: Bool,
        accentColor: Color = AccentTheme.blue.color
    ) -> some View {
        modifier(
            GlassCardSurface(
                isHovering: isHovering,
                isSelected: isSelected,
                isOverdue: isOverdue,
                isDueToday: isDueToday,
                isCompleted: isCompleted,
                accentColor: accentColor
            )
        )
    }
}

struct UndoCountdownBar: View {
    let accentColor: Color
    @State private var remainingFraction: CGFloat = 1.0

    var body: some View {
        GeometryReader { proxy in
            Capsule(style: .continuous)
                .fill(accentColor.opacity(0.65))
                .frame(width: max(0, proxy.size.width * remainingFraction), height: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 2)
        .onAppear {
            remainingFraction = 1.0
            withAnimation(.linear(duration: 4.0)) {
                remainingFraction = 0.0
            }
        }
    }
}

extension TodoGroupColor {
    var color: Color {
        switch self {
        case .blue: return Color(red: 0.08, green: 0.48, blue: 0.96)
        case .indigo: return .indigo
        case .teal: return .teal
        case .green: return .green
        case .orange: return .orange
        case .pink: return .pink
        case .red: return .red
        case .gray: return .secondary
        }
    }
}

struct TodoGroupBadge: View {
    let group: TodoGroup
    let font: Font

    init(group: TodoGroup, font: Font) {
        self.group = group
        self.font = font
    }

    init(group: TodoGroup, settings: AppSettings) {
        self.group = group
        self.font = settings.font(size: 11.5, weight: .medium, minSize: 10.5, maxSize: 14.5)
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(group.color.color)
                .frame(width: 6, height: 6)

            Text(group.name)
                .font(font)
                .lineLimit(1)
        }
        .foregroundStyle(group.color.color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(group.color.color.opacity(0.13))
        )
    }
}

#if os(macOS)
struct WindowLevelConfigurator: NSViewRepresentable {
    let alwaysOnTop: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in
            view.window?.level = alwaysOnTop ? .floating : .normal
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.window?.level = alwaysOnTop ? .floating : .normal
    }
}
#endif
