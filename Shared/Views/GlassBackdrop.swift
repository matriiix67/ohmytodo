#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import SwiftUI

/// Lightweight cross-platform haptic feedback guarded against XCTest side effects.
enum HapticFeedback {
    enum Style {
        case generic
        case alignment
        case levelChange
    }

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
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
        case .alignment:
            let generator = UISelectionFeedbackGenerator()
            generator.selectionChanged()
        case .levelChange:
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        }
        #endif
    }
}

/// Ambient translucent backdrop giving macOS 26 and iOS 26 Liquid Glass controls rich depth in both Light and Dark modes.
struct AmbientGlassBackdrop: View {
    var accentTheme: AccentTheme = .blue
    var style: GlassBackdropStyle = .vivid
    var showBaseCanvas: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    private var accentColor: Color {
        accentTheme.color
    }

    var body: some View {
        ZStack {
            #if os(iOS)
            if showBaseCanvas {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [
                            Color(red: 0.05, green: 0.06, blue: 0.09),
                            Color(red: 0.07, green: 0.08, blue: 0.12).opacity(0.96),
                            Color.black
                        ]
                        : [
                            Color(.systemGroupedBackground),
                            Color(.systemGroupedBackground).opacity(0.95),
                            Color(.secondarySystemGroupedBackground)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                LinearGradient(
                    colors: [
                        accentColor.opacity(colorScheme == .dark ? 0.10 : 0.06),
                        accentTheme.secondaryGlowColor.opacity(colorScheme == .dark ? 0.06 : 0.05),
                        .clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            #endif

            if style == .frosted {
                Rectangle()
                    .fill(.regularMaterial)
            }

            if style != .subtle {
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let h = proxy.size.height
                    let primaryOpacity = glowOpacityPrimary
                    let secondaryOpacity = glowOpacitySecondary

                    let circle1Size = max(w, 320) * 0.85
                    let circle2Size = max(w, 300) * 0.78
                    let circle3Size = max(w, 280) * 0.72

                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        accentColor.opacity(primaryOpacity),
                                        .clear
                                    ],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: circle1Size * 0.5
                                )
                            )
                            .frame(width: circle1Size, height: circle1Size)
                            .offset(x: -w * 0.28, y: -h * 0.30)

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        accentTheme.secondaryGlowColor.opacity(secondaryOpacity),
                                        .clear
                                    ],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: circle2Size * 0.5
                                )
                            )
                            .frame(width: circle2Size, height: circle2Size)
                            .offset(x: w * 0.32, y: h * 0.18)

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        accentTheme.tertiaryGlowColor.opacity(secondaryOpacity),
                                        .clear
                                    ],
                                    center: .center,
                                    startRadius: 10,
                                    endRadius: circle3Size * 0.5
                                )
                            )
                            .frame(width: circle3Size, height: circle3Size)
                            .offset(x: -w * 0.22, y: h * 0.36)
                    }
                    .frame(width: w, height: h)
                    .drawingGroup()
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
    }

    private var glowOpacityPrimary: Double {
        #if os(iOS)
        switch (style, colorScheme) {
        case (.vivid, .dark): return 0.30
        case (.vivid, _): return 0.24
        case (.frosted, .dark): return 0.18
        case (.frosted, _): return 0.14
        case (.subtle, _): return 0.0
        }
        #else
        switch (style, colorScheme) {
        case (.vivid, .dark): return 0.20
        case (.vivid, _): return 0.13
        case (.frosted, .dark): return 0.11
        case (.frosted, _): return 0.07
        case (.subtle, _): return 0.0
        }
        #endif
    }

    private var glowOpacitySecondary: Double {
        #if os(iOS)
        switch (style, colorScheme) {
        case (.vivid, .dark): return 0.22
        case (.vivid, _): return 0.16
        case (.frosted, .dark): return 0.12
        case (.frosted, _): return 0.09
        case (.subtle, _): return 0.0
        }
        #else
        switch (style, colorScheme) {
        case (.vivid, .dark): return 0.14
        case (.vivid, _): return 0.09
        case (.frosted, .dark): return 0.07
        case (.frosted, _): return 0.045
        case (.subtle, _): return 0.0
        }
        #endif
    }
}

/// Crisp translucent card surface avoiding vibrancy washout on nested todo text.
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

        content
            .background {
                ZStack {
                    shape.fill(cardFillColor)
                    if isOverdue && !isCompleted {
                        shape.fill(Color.red.opacity(colorScheme == .dark ? 0.10 : 0.055))
                    } else if isSelected {
                        shape.fill(accentColor.opacity(colorScheme == .dark ? 0.16 : 0.085))
                    }
                }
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
                ZStack {
                    if colorScheme == .light {
                        shape.strokeBorder(Color.black.opacity(isHovering ? 0.10 : 0.07), lineWidth: 0.75)
                    }
                    shape.strokeBorder(borderGradient, lineWidth: isSelected ? 1.15 : 0.85)
                }
            }
            .shadow(
                color: Color.black.opacity(shadowOpacity),
                radius: isHovering ? 12 : 6,
                x: 0,
                y: isHovering ? 5 : 2
            )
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
        let topOpacity: Double = colorScheme == .dark
            ? (isHovering ? 0.28 : 0.16)
            : 0.90
        let bottomOpacity: Double = colorScheme == .dark ? 0.05 : 0.16
        return LinearGradient(
            colors: [
                Color.white.opacity(topOpacity),
                Color.white.opacity(bottomOpacity)
            ],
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

/// Animated 4-second countdown progress bar for the undo-deletion toast.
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

#if os(macOS)
/// Applies macOS floating window level when Always-on-Top is enabled.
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
