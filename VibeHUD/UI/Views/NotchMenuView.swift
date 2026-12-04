//
//  NotchMenuView.swift
//  VibeHUD
//
//  Minimal menu matching Dynamic Island aesthetic
//

import Combine
import ServiceManagement
import Sparkle
import SwiftUI

// MARK: - NotchMenuView

private struct MenuContentHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct NotchMenuView: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject private var updateManager = UpdateManager.shared
    @ObservedObject private var screenSelector = ScreenSelector.shared
    @ObservedObject private var soundSelector = SoundSelector.shared
    @ObservedObject private var analytics = AppAnalytics.shared
    @ObservedObject private var ringColors = AgentRingColorStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hookStates: [HookAgent: Bool] = [:]
    @State private var isHooksExpanded: Bool = false
    @State private var launchAtLogin: Bool = false
    @State private var colorEditingSource: SessionSource?

    var body: some View {
        // ScrollView so the menu gracefully scrolls when content exceeds the
        // panel height (e.g. both picker rows expanded on a small panel).
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 4) {
                // Back button
                MenuRow(
                    icon: "chevron.left",
                    label: "Back"
                ) {
                    viewModel.toggleMenu()
                }

                Divider()
                    .background(Color.white.opacity(0.08))
                    .padding(.vertical, 4)

                // Appearance settings
                ScreenPickerRow(screenSelector: screenSelector)
                SoundPickerRow(soundSelector: soundSelector)

                Divider()
                    .background(Color.white.opacity(0.08))
                    .padding(.vertical, 4)

                // System settings
                MenuToggleRow(
                    icon: "power",
                    label: "Launch at Login",
                    isOn: launchAtLogin
                ) {
                    do {
                        if launchAtLogin {
                            try SMAppService.mainApp.unregister()
                            launchAtLogin = false
                        } else {
                            try SMAppService.mainApp.register()
                            launchAtLogin = true
                        }
                    } catch {
                        print("Failed to toggle launch at login: \(error)")
                    }
                }

                Button {
                    if isHooksExpanded {
                        colorEditingSource = nil
                    }
                    isHooksExpanded.toggle()
                    viewModel.hookListExpanded = isHooksExpanded
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.7))
                            .frame(width: 16)

                        Text("Agent Hooks")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.7))

                        Spacer()

                        Image(systemName: isHooksExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.4))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.04))
                    )
                }
                .buttonStyle(.plain)

                if isHooksExpanded {
                    agentHookRow(.claude, label: "Claude", hook: .claude)
                    agentHookRow(.codex, label: "Codex", hook: .codex)
                    agentHookRow(.cursor, label: "Cursor", hook: .cursor)
                    agentHookRow(.pi, label: "Pi", hook: .pi)
                    agentHookRow(.opencode, label: "OpenCode", hook: .openCode)
                    agentHookRow(.workbuddy, label: "WorkBuddy", hook: .workBuddy)
                }

                Divider()
                    .background(Color.white.opacity(0.08))
                    .padding(.vertical, 4)

                // About
                MenuToggleRow(
                    icon: "chart.bar",
                    label: "Share Anonymous Usage",
                    isOn: analytics.isEnabled
                ) {
                    analytics.setEnabled(!analytics.isEnabled)
                }
                .help("Shares app usage, versions, language, system region and time zone. No session content or precise location.")

                UpdateRow(updateManager: updateManager)

                MenuRow(
                    icon: "star",
                    label: "Star on GitHub"
                ) {
                    if let url = URL(string: "https://github.com/section9-lab/VibeHUD") {
                        NSWorkspace.shared.open(url)
                    }
                }

                Divider()
                    .background(Color.white.opacity(0.08))
                    .padding(.vertical, 4)

                MenuRow(
                    icon: "xmark.circle",
                    label: "Quit",
                    isDestructive: true
                ) {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: MenuContentHeightPreferenceKey.self,
                        value: proxy.size.height
                    )
                }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(MenuContentHeightPreferenceKey.self) {
            viewModel.updateMenuContentHeight($0)
        }
        .onAppear {
            isHooksExpanded = viewModel.hookListExpanded
            refreshStates()
        }
        .onChange(of: viewModel.contentType) { _, newValue in
            if newValue == .menu {
                refreshStates()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            refreshStates()
        }
    }

    private func refreshStates() {
        hookStates = Dictionary(uniqueKeysWithValues: HookAgent.allCases.map {
            ($0, HookInstaller.isInstalled($0))
        })
        launchAtLogin = SMAppService.mainApp.status == .enabled
        screenSelector.refreshScreens()
    }

    private func hookState(for agent: HookAgent) -> Bool {
        hookStates[agent, default: false]
    }

    @ViewBuilder
    private func agentHookRow(_ source: SessionSource, label: String, hook: HookAgent) -> some View {
        MenuToggleRow(
            source: source,
            label: label,
            isOn: hookState(for: hook),
            isNested: true,
            ringColor: ringColors.color(for: source),
            isEditingColor: colorEditingSource == source,
            onRingColorTap: { toggleColorEditor(for: source) }
        ) {
            toggleHook(hook)
        }

        if colorEditingSource == source {
            AgentRingColorPicker(source: source, store: ringColors) {
                colorEditingSource = nil
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private func toggleColorEditor(for source: SessionSource) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            colorEditingSource = colorEditingSource == source ? nil : source
        }
    }

    private func toggleHook(_ agent: HookAgent) {
        if hookState(for: agent) {
            HookInstaller.uninstall(agent)
        } else {
            HookInstaller.install(agent)
        }
        hookStates[agent] = HookInstaller.isInstalled(agent)
    }
}

// MARK: - Update Row

struct UpdateRow: View {
    @ObservedObject var updateManager: UpdateManager
    @State private var isHovered = false
    @State private var isSpinning = false

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "v\(version)"
    }

    var body: some View {
        Button {
            updateManager.performPrimaryAction()
        } label: {
            HStack(spacing: 10) {
                // Icon
                ZStack {
                    if case .installing = updateManager.state {
                        Image(systemName: "gear")
                            .font(.system(size: 12))
                            .foregroundColor(TerminalColors.blue)
                            .rotationEffect(.degrees(isSpinning ? 360 : 0))
                            .animation(
                                .linear(duration: 1).repeatForever(autoreverses: false),
                                value: isSpinning
                            )
                            .onAppear { isSpinning = true }
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 12))
                            .foregroundColor(iconColor)
                    }
                }
                .frame(width: 16)

                // Label
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(labelColor)

                Spacer()

                // Right side: progress or status
                rightContent
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isHovered && isInteractive ? Color.white.opacity(0.08) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isInteractive)
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.2), value: updateManager.state)
    }

    // MARK: - Right Content

    @ViewBuilder
    private var rightContent: some View {
        switch updateManager.state {
        case .idle:
            Text(appVersion)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.4))

        case .upToDate:
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(TerminalColors.green)
                Text("Up to date")
                    .font(.system(size: 11))
                    .foregroundColor(TerminalColors.green)
            }

        case .checking, .installing:
            ProgressView()
                .scaleEffect(0.5)
                .frame(width: 12, height: 12)

        case .found(let version, _):
            HStack(spacing: 6) {
                Circle()
                    .fill(TerminalColors.green)
                    .frame(width: 6, height: 6)
                Text("v\(version)")
                    .font(.system(size: 11))
                    .foregroundColor(TerminalColors.green)
            }

        case .downloading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress)
                    .frame(width: 60)
                    .tint(TerminalColors.blue)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(TerminalColors.blue)
                    .frame(width: 32, alignment: .trailing)
            }

        case .extracting(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress)
                    .frame(width: 60)
                    .tint(TerminalColors.amber)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(TerminalColors.amber)
                    .frame(width: 32, alignment: .trailing)
            }

        case .readyToInstall(let version):
            HStack(spacing: 6) {
                Circle()
                    .fill(TerminalColors.green)
                    .frame(width: 6, height: 6)
                Text("v\(version)")
                    .font(.system(size: 11))
                    .foregroundColor(TerminalColors.green)
            }

        case .error:
            Text("Retry")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.5))
        }
    }

    // MARK: - Computed Properties

    private var icon: String {
        switch updateManager.state {
        case .idle:
            return "arrow.down.circle"
        case .checking:
            return "arrow.down.circle"
        case .upToDate:
            return "checkmark.circle.fill"
        case .found:
            return "arrow.down.circle.fill"
        case .downloading:
            return "arrow.down.circle"
        case .extracting:
            return "doc.zipper"
        case .readyToInstall:
            return "checkmark.circle.fill"
        case .installing:
            return "gear"
        case .error:
            return "exclamationmark.circle"
        }
    }

    private var iconColor: Color {
        switch updateManager.state {
        case .idle:
            return .white.opacity(isHovered ? 1.0 : 0.7)
        case .checking:
            return .white.opacity(0.7)
        case .upToDate:
            return TerminalColors.green
        case .found, .readyToInstall:
            return TerminalColors.green
        case .downloading:
            return TerminalColors.blue
        case .extracting:
            return TerminalColors.amber
        case .installing:
            return TerminalColors.blue
        case .error:
            return Color(red: 1.0, green: 0.4, blue: 0.4)
        }
    }

    private var label: String {
        switch updateManager.state {
        case .idle:
            return "Check for Updates"
        case .checking:
            return "Checking..."
        case .upToDate:
            return "Check for Updates"
        case .found:
            return "Update & Restart"
        case .downloading:
            return "Downloading..."
        case .extracting:
            return "Extracting..."
        case .readyToInstall:
            return "Update & Restart"
        case .installing:
            return "Installing..."
        case .error:
            return "Update failed"
        }
    }

    private var labelColor: Color {
        switch updateManager.state {
        case .idle, .upToDate:
            return .white.opacity(isHovered ? 1.0 : 0.7)
        case .checking, .downloading, .extracting, .installing:
            return .white.opacity(0.9)
        case .found, .readyToInstall:
            return TerminalColors.green
        case .error:
            return Color(red: 1.0, green: 0.4, blue: 0.4)
        }
    }

    private var isInteractive: Bool {
        updateManager.state.isInteractive
    }
}

struct MenuRow: View {
    let icon: String
    let label: String
    var isDestructive: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundColor(textColor)
                    .frame(width: 16)

                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(textColor)

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isHovered ? Color.white.opacity(0.08) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private var textColor: Color {
        if isDestructive {
            return Color(red: 1.0, green: 0.4, blue: 0.4)
        }
        return .white.opacity(isHovered ? 1.0 : 0.7)
    }
}

struct MenuToggleRow: View {
    let icon: String?
    let source: SessionSource?
    let label: String
    let isOn: Bool
    let isNested: Bool
    let ringColor: AgentRingColor?
    let isEditingColor: Bool
    let onRingColorTap: (() -> Void)?
    let action: () -> Void

    @State private var isHovered = false

    init(
        icon: String,
        label: String,
        isOn: Bool,
        isNested: Bool = false,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.source = nil
        self.label = label
        self.isOn = isOn
        self.isNested = isNested
        self.ringColor = nil
        self.isEditingColor = false
        self.onRingColorTap = nil
        self.action = action
    }

    init(
        source: SessionSource,
        label: String,
        isOn: Bool,
        isNested: Bool = false,
        ringColor: AgentRingColor? = nil,
        isEditingColor: Bool = false,
        onRingColorTap: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.icon = nil
        self.source = source
        self.label = label
        self.isOn = isOn
        self.isNested = isNested
        self.ringColor = ringColor
        self.isEditingColor = isEditingColor
        self.onRingColorTap = onRingColorTap
        self.action = action
    }

    var body: some View {
        // Separate sibling buttons rather than one row Button with controls inside:
        // tapping the swatch must never toggle the hook. The switch is a second
        // button with the same action, hidden from VoiceOver and keyboard focus.
        HStack(spacing: 8) {
            Button(action: action) {
                HStack(spacing: 10) {
                    if let source {
                        AgentBrandIcon(source: source, style: .monochrome, size: 14)
                            .frame(width: 16)
                    } else if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 12))
                            .foregroundColor(textColor)
                            .frame(width: 16)
                    }

                    Text(label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(textColor)

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityValue(isOn ? "On" : "Off")

            if let ringColor, let onRingColorTap {
                AgentColorSwatchButton(
                    color: ringColor,
                    isEditing: isEditingColor,
                    action: onRingColorTap
                )
            }

            Button(action: action) {
                MenuSwitch(isOn: isOn)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered ? Color.white.opacity(0.08) : Color.clear)
        )
        .padding(.leading, isNested ? 16 : 0)
        .onHover { isHovered = $0 }
    }

    private var textColor: Color {
        .white.opacity(isHovered ? 1.0 : 0.7)
    }
}
