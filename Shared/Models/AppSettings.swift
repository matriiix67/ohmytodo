#if os(macOS)
import AppKit
import CoreText
#elseif os(iOS)
import UIKit
#endif
import Foundation
import Observation
import SwiftUI

/// Appearance mode overriding or following system Light/Dark appearance.
enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var symbolName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    #if os(macOS)
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
    #endif
}

/// Curated accent colors used across Liquid Glass highlights and controls.
enum AccentTheme: String, CaseIterable, Identifiable, Sendable {
    case blue
    case indigo
    case teal
    case orange
    case pink
    case green

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blue: return "海洋蓝"
        case .indigo: return "星夜紫"
        case .teal: return "清透青"
        case .orange: return "暖阳橙"
        case .pink: return "樱花粉"
        case .green: return "森系绿"
        }
    }

    var color: Color {
        switch self {
        case .blue: return Color(red: 0.08, green: 0.48, blue: 0.96)
        case .indigo: return .indigo
        case .teal: return .teal
        case .orange: return .orange
        case .pink: return .pink
        case .green: return .green
        }
    }

    var secondaryGlowColor: Color {
        switch self {
        case .blue: return .cyan
        case .indigo: return .purple
        case .teal: return .mint
        case .orange: return .yellow
        case .pink: return .purple
        case .green: return .mint
        }
    }

    var tertiaryGlowColor: Color {
        switch self {
        case .blue: return .indigo
        case .indigo: return .cyan
        case .teal: return .blue
        case .orange: return .pink
        case .pink: return .orange
        case .green: return .teal
        }
    }
}

/// Backdrop glass intensity behind floating Liquid Glass elements.
enum GlassBackdropStyle: String, CaseIterable, Identifiable, Sendable {
    case vivid
    case subtle
    case frosted

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vivid: return "流光玻璃"
        case .subtle: return "通透素雅"
        case .frosted: return "柔和磨砂"
        }
    }
}

/// System font design preset.
enum AppFontStyle: String, CaseIterable, Identifiable, Sendable {
    case rounded
    case standard
    case serif
    case monospaced

    var id: String { rawValue }

    var label: String {
        switch self {
        case .rounded: return "圆润"
        case .standard: return "系统"
        case .serif: return "衬线"
        case .monospaced: return "等宽"
        }
    }

    var design: Font.Design {
        switch self {
        case .rounded: return .rounded
        case .standard: return .default
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }
}

/// Observable, UserDefaults-backed preferences for appearance, typography, and window behavior.
@MainActor
@Observable
final class AppSettings {
    static let minFontSize: Double = 13.0
    static let maxFontSize: Double = 22.0
    static let defaultFontSize: Double = 16.0

    private enum Keys {
        static let appearanceMode = "OhMyTodo.settings.appearanceMode"
        static let accentTheme = "OhMyTodo.settings.accentTheme"
        static let glassStyle = "OhMyTodo.settings.glassStyle"
        static let fontStyle = "OhMyTodo.settings.fontStyle"
        static let customFontFamily = "OhMyTodo.settings.customFontFamily"
        static let fontSize = "OhMyTodo.settings.fontSize"
        static let alwaysOnTop = "OhMyTodo.settings.alwaysOnTop"
        static let showMenuBarIcon = "OhMyTodo.settings.showMenuBarIcon"
        static let iCloudSyncEnabled = "OhMyTodo.settings.iCloudSyncEnabled"
    }

    private let userDefaults: UserDefaults
    private let applySystemAppearance: Bool

    var language: AppLanguage {
        didSet { userDefaults.set(language.rawValue, forKey: AppLanguage.defaultsKey) }
    }

    var appearanceMode: AppAppearanceMode {
        didSet {
            userDefaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
            syncNSAppearance()
        }
    }

    var accentTheme: AccentTheme {
        didSet {
            userDefaults.set(accentTheme.rawValue, forKey: Keys.accentTheme)
        }
    }

    var glassStyle: GlassBackdropStyle {
        didSet {
            userDefaults.set(glassStyle.rawValue, forKey: Keys.glassStyle)
        }
    }

    var fontStyle: AppFontStyle {
        didSet {
            userDefaults.set(fontStyle.rawValue, forKey: Keys.fontStyle)
        }
    }

    var customFontFamily: String {
        didSet {
            userDefaults.set(customFontFamily, forKey: Keys.customFontFamily)
        }
    }

    var fontSize: Double {
        didSet {
            let clamped = Self.clampFontSize(fontSize)
            if clamped != fontSize {
                fontSize = clamped
                return
            }
            userDefaults.set(fontSize, forKey: Keys.fontSize)
        }
    }

    var alwaysOnTop: Bool {
        didSet {
            userDefaults.set(alwaysOnTop, forKey: Keys.alwaysOnTop)
        }
    }

    var showMenuBarIcon: Bool {
        didSet {
            userDefaults.set(showMenuBarIcon, forKey: Keys.showMenuBarIcon)
        }
    }

    var iCloudSyncEnabled: Bool {
        didSet {
            userDefaults.set(iCloudSyncEnabled, forKey: Keys.iCloudSyncEnabled)
        }
    }

    init(
        userDefaults: UserDefaults = .standard,
        applySystemAppearance: Bool = !RuntimeEnvironment.isRunningTests
    ) {
        self.userDefaults = userDefaults
        self.applySystemAppearance = applySystemAppearance
        self.language = .saved(in: userDefaults)

        if let raw = userDefaults.string(forKey: Keys.appearanceMode),
           let mode = AppAppearanceMode(rawValue: raw) {
            self.appearanceMode = mode
        } else {
            self.appearanceMode = .system
        }

        if let raw = userDefaults.string(forKey: Keys.accentTheme),
           let theme = AccentTheme(rawValue: raw) {
            self.accentTheme = theme
        } else {
            self.accentTheme = .blue
        }

        if let raw = userDefaults.string(forKey: Keys.glassStyle),
           let style = GlassBackdropStyle(rawValue: raw) {
            self.glassStyle = style
        } else {
            self.glassStyle = .vivid
        }

        if let raw = userDefaults.string(forKey: Keys.fontStyle),
           let style = AppFontStyle(rawValue: raw) {
            self.fontStyle = style
        } else {
            self.fontStyle = .rounded
        }

        self.customFontFamily = userDefaults.string(forKey: Keys.customFontFamily) ?? ""

        if userDefaults.object(forKey: Keys.fontSize) != nil {
            self.fontSize = Self.clampFontSize(userDefaults.double(forKey: Keys.fontSize))
        } else {
            self.fontSize = Self.defaultFontSize
        }

        self.alwaysOnTop = userDefaults.bool(forKey: Keys.alwaysOnTop)

        if userDefaults.object(forKey: Keys.showMenuBarIcon) != nil {
            self.showMenuBarIcon = userDefaults.bool(forKey: Keys.showMenuBarIcon)
        } else {
            self.showMenuBarIcon = true
        }

        self.iCloudSyncEnabled = userDefaults.bool(forKey: Keys.iCloudSyncEnabled)

        syncNSAppearance()
    }

    // MARK: - Computed Helpers

    var accentColor: Color {
        accentTheme.color
    }

    var fontScale: CGFloat {
        CGFloat(fontSize / Self.defaultFontSize)
    }

    func font(
        size base: CGFloat,
        weight: Font.Weight = .regular,
        minSize: CGFloat? = nil,
        maxSize: CGFloat? = nil
    ) -> Font {
        var scaled = base * fontScale
        if let minSize {
            scaled = max(minSize, scaled)
        }
        if let maxSize {
            scaled = min(maxSize, scaled)
        }

        if customFontFamily.isEmpty {
            return .system(size: scaled, weight: weight, design: fontStyle.design)
        }
        return .custom(customFontFamily, size: scaled).weight(weight)
    }

    func resetToDefaults() {
        language = .system
        appearanceMode = .system
        accentTheme = .blue
        glassStyle = .vivid
        fontStyle = .rounded
        customFontFamily = ""
        fontSize = Self.defaultFontSize
        alwaysOnTop = false
        showMenuBarIcon = true
        iCloudSyncEnabled = false
    }

    static func clampFontSize(_ value: Double) -> Double {
        min(max(value, minFontSize), maxFontSize)
    }

    /// Returns installed platform font families with popular CJK/Latin choices prioritized at the top.
    nonisolated static func availableFontFamilies() -> [String] {
        #if os(macOS)
        let familyNames = (CTFontManagerCopyAvailableFontFamilyNames() as? [String]) ?? []
        #elseif os(iOS)
        let familyNames = UIFont.familyNames
        #else
        let familyNames: [String] = []
        #endif
        let installed = Set(familyNames)
        let preferred = [
            "PingFang SC",
            "Hiragino Sans GB",
            "Songti SC",
            "Kaiti SC",
            "Heiti SC",
            "SF Pro",
            "New York",
            "Avenir Next",
            "Helvetica Neue",
            "Menlo"
        ]

        let prioritized = preferred.filter { installed.contains($0) }
        let prioritizedSet = Set(prioritized)
        let remaining = installed.filter { !prioritizedSet.contains($0) }.sorted()
        return prioritized + remaining
    }

    func syncNSAppearance() {
        #if os(macOS)
        guard applySystemAppearance, let app = NSApp else { return }
        let target = appearanceMode.nsAppearance
        if app.appearance?.name != target?.name {
            app.appearance = target
        }
        #endif
    }
}
