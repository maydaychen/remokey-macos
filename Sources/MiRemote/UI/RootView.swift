import SwiftUI
import AppKit
import CoreBluetooth

enum SidebarItem: String, CaseIterable, Identifiable {
    case mapping, profile, voice, statistics, general
    var id: String { rawValue }

    var title: String {
        switch self {
        case .mapping: return "按键映射"
        case .profile: return "场景配置"
        case .voice:   return "语音"
        case .statistics: return "统计"
        case .general: return "通用"
        }
    }
    var icon: String {
        switch self {
        case .mapping: return "dpad"
        case .profile: return "rectangle.stack"
        case .voice:   return "mic"
        case .statistics: return "chart.bar.xaxis"
        case .general: return "gearshape"
        }
    }
}

@MainActor
struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var selection: SidebarItem = .mapping
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showOnboarding = false
    @State private var showHealthCheck = false
    @State private var showReauth = false

    static let sidebarWidth: CGFloat = 240

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            VStack(alignment: .leading, spacing: 0) {
                sidebarHeader
                SidebarNavigation(selection: $selection)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.surfaceCard.ignoresSafeArea())
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(Self.sidebarWidth)
        } detail: {
            VStack(spacing: 0) {
                if let warning = model.configLoadWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(Theme.warning)
                        .padding(Spacing.cardPadding)
                }
                switch selection {
                case .mapping: MappingPage()
                case .profile: ProfilePage(selection: $selection)
                case .voice:   VoicePage()
                case .statistics: StatisticsPage()
                case .general: GeneralPage(onShowOnboarding: { showOnboarding = true },
                                           onShowHealthCheck: { showHealthCheck = true })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.surface.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .help(columnVisibility == .detailOnly ? "显示侧边栏" : "隐藏侧边栏")
                    .accessibilityLabel(columnVisibility == .detailOnly ? "显示侧边栏" : "隐藏侧边栏")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .tint(Theme.primary)
        .background(Theme.surface.ignoresSafeArea())
        .frame(minWidth: 860, minHeight: 560)
        .sheet(isPresented: $showOnboarding) { OnboardingWizard() }
        .sheet(isPresented: $showHealthCheck) { HealthCheckSheet() }
        .sheet(isPresented: $showReauth) { ReauthSheet() }
        .alert("无法保存配置", isPresented: Binding(
            get: { model.configSaveError != nil },
            set: { if !$0 { model.configSaveError = nil } })) {
            Button("放弃本次更改", role: .cancel) { model.discardPendingConfig() }
            Button("重试") { model.retryConfigSave() }
        } message: {
            Text(model.configSaveError ?? "配置未保存，当前继续使用上次生效设置。")
        }
        .onAppear {
            let lostPermissions = PermissionMemory.lostPermissions()
            // 每次进程启动都按当前真实权限重检。完成过向导只代表用户走完流程，
            // 不能掩盖后来拒绝/撤销/签名变化导致的失权。
            // 已完成过首启但 AX/输入监控失权时优先走精简重授权，不重复 BlackHole/配对。
            if PermissionGate.shouldUseReauth(
                hasCompletedOnboarding: model.hasCompletedOnboarding,
                bluetooth: CBCentralManager.authorization,
                lostCorePermissions: lostPermissions) {
                showReauth = true
            } else if PermissionGate.needsOnboarding(
                hasCompletedOnboarding: model.hasCompletedOnboarding,
                bluetooth: CBCentralManager.authorization,
                accessibility: EnvironmentCheck.accessibility().state,
                inputMonitoring: EnvironmentCheck.inputMonitoring().state) {
                showOnboarding = true
            }
            PermissionMemory.snapshot()
        }
        .onReceive(NotificationCenter.default.publisher(for: .miremoteShowHealthCheck)) { _ in
            showHealthCheck = true
        }
    }

    private var sidebarHeader: some View {
        HStack(spacing: Spacing.intra) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.badge)
                    .fill(LinearGradient(colors: [Color(white: 0.28), Color(white: 0.12)],
                                         startPoint: .top, endPoint: .bottom))
                Image(systemName: "av.remote")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("遥控器控制台").font(.headline).foregroundStyle(Theme.onSurface)
                HStack(spacing: 4) {
                    Text("MI RC 2 Pro").font(.caption2).foregroundStyle(Theme.secondary)
                    if let pct = model.batteryPercent {
                        Image(systemName: batterySymbol(pct)).font(.caption2).foregroundStyle(Theme.secondary)
                        Text("\(pct)%").font(.caption2).foregroundStyle(Theme.secondary)
                    } else if model.connected {
                        ProgressView().controlSize(.mini)
                        Text("正在读取电量…").font(.caption2).foregroundStyle(Theme.secondary)
                    } else {
                        Image(systemName: "battery.0percent").font(.caption2).foregroundStyle(Theme.secondary.opacity(0.7))
                        Text("电量待连接").font(.caption2).foregroundStyle(Theme.secondary.opacity(0.7))
                    }
                }
            }
        }
        .padding(.horizontal, Spacing.rowH + 2)
        .padding(.top, Spacing.rowH)
        .padding(.bottom, Spacing.intra)
        .accessibilityElement(children: .combine)
    }

    private func batterySymbol(_ pct: Int) -> String {
        switch pct {
        case 0..<15:  return "battery.0percent"
        case 15..<40: return "battery.25percent"
        case 40..<65: return "battery.50percent"
        case 65..<90: return "battery.75percent"
        default:      return "battery.100percent"
        }
    }
}

/// 自绘侧栏导航：选中项为 primary 圆角底，⌘1–⌘5 与上下方向键可切换页面。
@MainActor
private struct SidebarNavigation: View {
    @Binding var selection: SidebarItem
    @State private var hovered: SidebarItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                itemButton(item, number: index + 1)
            }
        }
        .padding(.horizontal, Spacing.intra)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { move(by: -1) }
        .onKeyPress(.downArrow) { move(by: 1) }
        .animation(Motion.optional(.easeInOut(duration: 0.15), reduceMotion: reduceMotion), value: selection)
        .animation(Motion.optional(.easeInOut(duration: 0.15), reduceMotion: reduceMotion), value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("页面导航")
    }

    private func itemButton(_ item: SidebarItem, number: Int) -> some View {
        let isSelected = selection == item
        return Button {
            selection = item
        } label: {
            HStack(spacing: Spacing.intra) {
                Image(systemName: item.icon)
                    .foregroundStyle(isSelected ? Theme.onPrimary : Theme.secondary)
                    .frame(width: 20)
                Text(item.title)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? Theme.onPrimary : Theme.onSurface)
                Spacer(minLength: 0)
                Text("⌘\(number)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isSelected ? Theme.onPrimary.opacity(0.75) : Theme.secondary)
                    .opacity(isSelected || hovered == item ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Spacing.intra)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(isSelected ? Theme.primary : (hovered == item ? Theme.surfaceElevated : .clear),
                        in: RoundedRectangle(cornerRadius: Radius.badge, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.badge, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character(String(number))), modifiers: .command)
        .onHover { hovered = $0 ? item : (hovered == item ? nil : hovered) }
        .help("\(item.title)（⌘\(number)）")
        .accessibilityLabel(item.title)
        .accessibilityHint("快捷键 Command \(number)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func move(by offset: Int) -> KeyPress.Result {
        let items = SidebarItem.allCases
        guard let index = items.firstIndex(of: selection) else { return .ignored }
        let next = index + offset
        guard items.indices.contains(next) else { return .handled }
        selection = items[next]
        return .handled
    }
}

/// 启动权限门槛的纯判定，避免 UI 生命周期把「向导已完成」误当成「权限仍有效」。
enum PermissionGate {
    static func shouldUseReauth(hasCompletedOnboarding: Bool,
                                bluetooth: CBManagerAuthorization,
                                lostCorePermissions: [String]) -> Bool {
        hasCompletedOnboarding && bluetooth == .allowedAlways && !lostCorePermissions.isEmpty
    }

    static func needsOnboarding(hasCompletedOnboarding: Bool,
                                bluetooth: CBManagerAuthorization,
                                accessibility: EnvCheckState,
                                inputMonitoring: EnvCheckState) -> Bool {
        !hasCompletedOnboarding
            || bluetooth != .allowedAlways
            || accessibility != .granted
            || inputMonitoring != .granted
    }
}

extension Notification.Name {
    static let miremoteShowHealthCheck = Notification.Name("com.miremote.showHealthCheck")
}
