import AppKit
import SwiftUI

/// Native macOS 26 Liquid Glass settings window with live preview of appearance, font, and behavior.
struct SettingsView: View {
    @Bindable var settings: AppSettings
    @Bindable var store: TodoStore

    @Environment(\.colorScheme) private var colorScheme
    @State private var installedFontFamilies: [String] = SettingsView.cachedFontFamilies ?? []
    @State private var isSendingTestNotification: Bool = false
    @State private var testNotificationFeedback: String?

    @MainActor private static var cachedFontFamilies: [String]?

    private let fontSizePresets: [(label: String, size: Double)] = [
        ("紧凑 14", 14),
        ("标准 16", 16),
        ("大号 18", 18),
        ("超大 20", 20)
    ]

    var body: some View {
        ZStack {
            AmbientGlassBackdrop(accentTheme: settings.accentTheme, style: settings.glassStyle)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    previewSection
                    appearanceSection
                    typographySection
                    behaviorSection
                    iCloudSyncSection
                    notificationsSection
                    footerSection
                }
                .padding(20)
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
        }
        .frame(width: 460, height: 600)
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .tint(settings.accentColor)
        .containerBackground(.ultraThinMaterial, for: .window)
        .task {
            if installedFontFamilies.isEmpty {
                let loaded = await Task.detached(priority: .userInitiated) {
                    AppSettings.availableFontFamilies()
                }.value
                Self.cachedFontFamilies = loaded
                installedFontFamilies = loaded
            }
            await store.refreshNotificationAuthStatus()
        }
    }

    // MARK: - Live Preview Card

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("实时效果预览", symbol: "sparkles")

            HStack(spacing: 12) {
                Image(systemName: "circle")
                    .font(.system(size: min(max(22 * settings.fontScale, 18), 28), weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.48) : Color.black.opacity(0.36))
                    .frame(width: 26, height: 26)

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

    // MARK: - Section 1: Appearance & Theme

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("外观与主题", symbol: "paintpalette.fill")

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("外观模式")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            let isSelected = settings.appearanceMode == mode
                            Button {
                                settings.appearanceMode = mode
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: mode.symbolName)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(isSelected ? settings.accentColor : .secondary)
                                    Text(mode.label)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(isSelected ? settings.accentColor : .primary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .settingsOptionSurface(
                                    isSelected: isSelected,
                                    accentColor: settings.accentColor,
                                    cornerRadius: 12
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("主题强调色")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        ForEach(AccentTheme.allCases) { theme in
                            let isSelected = settings.accentTheme == theme
                            Button {
                                settings.accentTheme = theme
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(theme.color)
                                        .frame(width: 28, height: 28)

                                    if isSelected {
                                        Circle()
                                            .strokeBorder(Color.white.opacity(0.9), lineWidth: 2)
                                            .frame(width: 28, height: 28)
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .padding(2)
                                .overlay {
                                    if isSelected {
                                        Circle()
                                            .strokeBorder(theme.color.opacity(0.55), lineWidth: 1.5)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .help(theme.label)
                        }
                        Spacer()
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("玻璃材质")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        ForEach(GlassBackdropStyle.allCases) { style in
                            let isSelected = settings.glassStyle == style
                            Button {
                                settings.glassStyle = style
                            } label: {
                                Text(style.label)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(isSelected ? settings.accentColor : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .settingsOptionSurface(
                                        isSelected: isSelected,
                                        accentColor: settings.accentColor
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
            .glassCardSurface(
                isHovering: false,
                isSelected: false,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }

    // MARK: - Section 2: Typography

    private var typographySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("字体与字号", symbol: "textformat.size")

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("字体风格")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        ForEach(AppFontStyle.allCases) { style in
                            let isSelected = settings.customFontFamily.isEmpty && settings.fontStyle == style
                            Button {
                                settings.customFontFamily = ""
                                settings.fontStyle = style
                            } label: {
                                Text(style.label)
                                    .font(.system(size: 13, weight: .medium, design: style.design))
                                    .foregroundStyle(isSelected ? settings.accentColor : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .settingsOptionSurface(
                                        isSelected: isSelected,
                                        accentColor: settings.accentColor
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                FontFamilyPickerRow(
                    selection: settings.customFontFamily,
                    families: installedFontFamilies
                ) { newValue in
                    settings.customFontFamily = newValue
                }
                .equatable()

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("字号大小")
                            .font(.system(size: 13.5, weight: .medium))
                        Spacer()
                        Text("\(Int(settings.fontSize.rounded())) pt")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(settings.accentColor)
                    }

                    Slider(
                        value: $settings.fontSize,
                        in: AppSettings.minFontSize...AppSettings.maxFontSize,
                        step: 1
                    )

                    HStack(spacing: 8) {
                        ForEach(fontSizePresets, id: \.size) { preset in
                            let isSelected = Int(settings.fontSize.rounded()) == Int(preset.size)
                            Button {
                                settings.fontSize = preset.size
                            } label: {
                                Text(preset.label)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(isSelected ? settings.accentColor : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .settingsOptionSurface(
                                        isSelected: isSelected,
                                        accentColor: settings.accentColor
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
            .glassCardSurface(
                isHovering: false,
                isSelected: false,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }

    // MARK: - Section 3: Window & Behavior

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("窗口与行为", symbol: "macwindow")

            VStack(alignment: .leading, spacing: 12) {
                Toggle("窗口置顶悬浮（始终位于最前）", isOn: $settings.alwaysOnTop)
                    .font(.system(size: 13.5, weight: .medium))

                Divider()

                Toggle("在顶部菜单栏显示图标与角标", isOn: $settings.showMenuBarIcon)
                    .font(.system(size: 13.5, weight: .medium))

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Dock 角标统计口径")
                        .font(.system(size: 13.5, weight: .medium))

                    HStack(spacing: 8) {
                        ForEach(BadgeCountMode.allCases, id: \.self) { mode in
                            let isSelected = store.badgeMode == mode
                            Button {
                                store.badgeMode = mode
                            } label: {
                                Text(mode.displayLabel)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(isSelected ? settings.accentColor : .primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .settingsOptionSurface(
                                        isSelected: isSelected,
                                        accentColor: settings.accentColor
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Text(store.badgeMode.helpDescription)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .glassCardSurface(
                isHovering: false,
                isSelected: false,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }

    // MARK: - Section 4: iCloud Sync

    private var iCloudSyncSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("iCloud 同步", symbol: "icloud.fill")

            VStack(alignment: .leading, spacing: 12) {
                Toggle(
                    "开启 iCloud Drive 同步",
                    isOn: Binding(
                        get: { settings.iCloudSyncEnabled },
                        set: { newValue in
                            settings.iCloudSyncEnabled = newValue
                            Task {
                                let succeeded = await store.setICloudSyncEnabled(newValue)
                                if newValue && !succeeded {
                                    settings.iCloudSyncEnabled = false
                                }
                            }
                        }
                    )
                )
                .font(.system(size: 13.5, weight: .medium))

                Divider()

                HStack(spacing: 8) {
                    syncStatusIcon
                    Text(syncStatusDescription)
                        .font(.system(size: 12.5))
                        .foregroundStyle(syncStatusColor)
                        .lineLimit(2)

                    Spacer(minLength: 0)
                }

                if settings.iCloudSyncEnabled {
                    HStack(spacing: 8) {
                        Button("立即同步") {
                            Task {
                                await store.syncWithCloudNow()
                            }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .disabled(store.syncState == .syncing)

                        if let dirURL = store.iCloudSyncDirectoryURL {
                            Button("在访达中显示") {
                                if !FileManager.default.fileExists(atPath: dirURL.path) {
                                    try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                                }
                                NSWorkspace.shared.open(dirURL)
                            }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                        }

                        Spacer()
                    }
                }

                Text("通过共享 iCloud 容器（iCloud.com.ohmytodo.app）在 Mac 与 iPhone 之间自动同步并无冲突合并。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .glassCardSurface(
                isHovering: false,
                isSelected: false,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }

    @ViewBuilder
    private var syncStatusIcon: some View {
        switch store.syncState {
        case .disabled:
            Image(systemName: "icloud.slash")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        case .syncing:
            ProgressView()
                .controlSize(.small)
        case .synced:
            Image(systemName: "checkmark.icloud.fill")
                .font(.system(size: 13.5))
                .foregroundStyle(.green)
        case .unavailable, .error:
            Image(systemName: "exclamationmark.icloud.fill")
                .font(.system(size: 13.5))
                .foregroundStyle(.orange)
        }
    }

    private var syncStatusDescription: String {
        switch store.syncState {
        case .disabled:
            return "当前仅保存在本地设备"
        case .syncing:
            return "正在与 iCloud Drive 同步..."
        case .synced(let date):
            return "已同步（\(TodoSorter.formatSyncTime(date))）"
        case .unavailable(let reason), .error(let reason):
            return reason
        }
    }

    private var syncStatusColor: Color {
        switch store.syncState {
        case .disabled, .syncing:
            return .secondary
        case .synced:
            return .green
        case .unavailable, .error:
            return .orange
        }
    }

    // MARK: - Section 5: Notifications

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("通知与提醒", symbol: "bell.badge.fill")

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(notificationStatusColor)
                        .frame(width: 9, height: 9)

                    Text(notificationStatusText)
                        .font(.system(size: 13.5, weight: .medium))

                    Spacer()

                    if store.notificationAuthStatus == .notDetermined {
                        Button("请求权限") {
                            Task {
                                await store.requestNotificationPermission()
                            }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    } else if store.notificationAuthStatus == .denied {
                        Button("前往系统设置") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                }

                Divider()

                HStack(spacing: 12) {
                    Button {
                        guard !isSendingTestNotification else { return }
                        isSendingTestNotification = true
                        testNotificationFeedback = nil
                        Task {
                            let result = await store.sendTestNotification()
                            switch result {
                            case .scheduled:
                                testNotificationFeedback = "已安排测试通知，3 秒后弹出横幅..."
                            case .permissionDenied:
                                testNotificationFeedback = "请先前往系统设置开启通知权限"
                            case .failed(let reason):
                                testNotificationFeedback = "发送失败：\(reason)"
                            }
                            isSendingTestNotification = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bell.and.waves.left.and.right.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text(isSendingTestNotification ? "发送中..." : "3 秒后发送测试通知")
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(isSendingTestNotification)

                    Spacer(minLength: 0)
                }

                if let testNotificationFeedback {
                    Text(testNotificationFeedback)
                        .font(.system(size: 12))
                        .foregroundStyle(store.notificationAuthStatus == .denied ? .orange : .secondary)
                } else {
                    Text("可一键验证系统横幅、提示音及「标记完成 / 推迟 10 分钟」交互按钮。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .glassCardSurface(
                isHovering: false,
                isSelected: false,
                isOverdue: false,
                isCompleted: false,
                accentColor: settings.accentColor
            )
        }
    }

    private var notificationStatusColor: Color {
        switch store.notificationAuthStatus {
        case .authorized: return .green
        case .notDetermined: return .orange
        case .denied: return .red
        }
    }

    private var notificationStatusText: String {
        switch store.notificationAuthStatus {
        case .authorized: return "系统通知已开启"
        case .notDetermined: return "尚未授权系统通知"
        case .denied: return "系统通知权限未开启"
        }
    }

    private var footerSection: some View {
        HStack {
            Spacer()
            Button("恢复默认设置") {
                settings.resetToDefaults()
                Task {
                    _ = await store.setICloudSyncEnabled(false)
                }
            }
            .buttonStyle(.glass)
            Spacer()
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func sectionTitle(_ title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(settings.accentColor)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
        }
        .padding(.horizontal, 4)
    }
}

/// Isolated equatable font family picker so appearance toggles never rebuild the 400-item menu.
private struct FontFamilyPickerRow: View, Equatable {
    let selection: String
    let families: [String]
    let onSelect: @MainActor (String) -> Void

    nonisolated static func == (lhs: FontFamilyPickerRow, rhs: FontFamilyPickerRow) -> Bool {
        lhs.selection == rhs.selection && lhs.families.count == rhs.families.count
    }

    var body: some View {
        HStack {
            Text("自定义字体")
                .font(.system(size: 13.5, weight: .medium))

            Spacer()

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

private extension View {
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
