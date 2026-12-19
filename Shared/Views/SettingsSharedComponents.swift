import SwiftUI

struct LanguagePicker: View {
    @Bindable var settings: AppSettings
    let store: TodoStore

    var body: some View {
        HStack {
            Label("语言", systemImage: "globe")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Picker("语言", selection: $settings.language) {
                Text("跟随系统").tag(AppLanguage.system)
                Text(verbatim: "简体中文").tag(AppLanguage.simplifiedChinese)
                Text(verbatim: "English").tag(AppLanguage.english)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCardSurface(isHovering: false, isSelected: false, isOverdue: false,
                          isCompleted: false, accentColor: settings.accentColor)
        .onChange(of: settings.language) { _, language in
            store.updateLanguage(language)
        }
    }
}

/// Shared section header used across macOS and iOS settings views.
struct SettingsSectionTitle: View {
    let title: String
    let symbol: String
    let accentColor: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accentColor)
            Text(LocalizedStringKey(title))
                .font(.system(size: 14, weight: .semibold))
        }
        .padding(.horizontal, 4)
    }
}

/// Shared live todo card preview showing accent color, typography, and card styling in Settings.
struct SettingsLivePreviewCard: View {
    let settings: AppSettings

    @Environment(\.colorScheme) private var colorScheme

    private var iconSize: CGFloat {
        #if os(iOS)
        min(max(24 * settings.fontScale, 20), 30)
        #else
        min(max(22 * settings.fontScale, 18), 28)
        #endif
    }

    private var iconFrame: CGFloat {
        #if os(iOS)
        28
        #else
        26
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsSectionTitle(title: "实时效果预览", symbol: "sparkles", accentColor: settings.accentColor)

            HStack(spacing: 12) {
                Image(systemName: "circle")
                    .font(.system(size: iconSize, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.48) : Color.black.opacity(0.36))
                    .frame(width: iconFrame, height: iconFrame)

                VStack(alignment: .leading, spacing: 5) {
                    Text("下午 15:00 评审产品设计")
                        .font(settings.font(size: 16, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.88))

                    HStack(spacing: 5) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("今天 15:00")
                            .font(settings.font(size: 12.5, weight: .medium, minSize: 11, maxSize: 15))
                    }
                    .foregroundStyle(settings.accentColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(settings.accentColor.opacity(0.14))
                    )
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glassCardSurface(
                isHovering: false,
                isSelected: true,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }
}

/// Isolated equatable font family picker so font-size slider drags and theme toggles never rebuild the full menu.
struct EquatableFontFamilyPickerRow: View, Equatable {
    let selection: String
    let families: [String]
    let onSelect: @MainActor (String) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selection == rhs.selection && lhs.families == rhs.families
    }

    var body: some View {
        HStack {
            Text("自定义字体")
                .font(.system(size: 13.5, weight: .medium))

            Spacer()

            #if os(iOS)
            Picker(
                "自定义字体",
                selection: Binding(
                    get: { selection },
                    set: { onSelect($0) }
                )
            ) {
                Text("跟随风格（推荐）").tag("")
                ForEach(families, id: \.self) { family in
                    Text(family).tag(family)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            #else
            Picker(
                "",
                selection: Binding(
                    get: { selection },
                    set: { onSelect($0) }
                )
            ) {
                Text("跟随风格（推荐）").tag("")
                Divider()
                ForEach(families, id: \.self) { family in
                    Text(family).tag(family)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 210)
            #endif
        }
    }
}

private struct SettingsOptionSurfaceModifier: ViewModifier {
    let isSelected: Bool
    let accentColor: Color
    let cornerRadius: CGFloat?

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background {
                if let cornerRadius {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(fillColor)
                } else {
                    Capsule(style: .continuous)
                        .fill(fillColor)
                }
            }
            .overlay {
                if let cornerRadius {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: isSelected ? 1.0 : 0.6)
                } else {
                    Capsule(style: .continuous)
                        .strokeBorder(borderColor, lineWidth: isSelected ? 1.0 : 0.6)
                }
            }
            .contentShape(Rectangle())
    }

    private var fillColor: Color {
        if isSelected {
            return accentColor.opacity(colorScheme == .dark ? 0.24 : 0.14)
        }
        return colorScheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.045)
    }

    private var borderColor: Color {
        if isSelected {
            return accentColor.opacity(0.45)
        }
        return colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
    }
}

extension View {
    func settingsOptionSurface(
        isSelected: Bool,
        accentColor: Color,
        cornerRadius: CGFloat? = nil
    ) -> some View {
        modifier(
            SettingsOptionSurfaceModifier(
                isSelected: isSelected,
                accentColor: accentColor,
                cornerRadius: cornerRadius
            )
        )
    }
}
