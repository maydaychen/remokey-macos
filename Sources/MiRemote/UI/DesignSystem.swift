import SwiftUI

// MARK: - 全局设计常量（HIG 对齐：统一间距 / 圆角 / 动效，消灭散落的魔法数字）

/// 间距体系：页面 24 / 组间 20 / 组内 10 / 行内 14×8。
enum Spacing {
    /// 页面内容四周留白
    static let page: CGFloat = 24
    /// 分组（卡片）之间的垂直距离
    static let section: CGFloat = 20
    /// 组内元素间距（图标与文字、标题与卡片）
    static let intra: CGFloat = 10
    /// 行左右内边距
    static let rowH: CGFloat = 14
    /// 行上下内边距
    static let rowV: CGFloat = 8
    /// 表单行最小高度
    static let rowMinHeight: CGFloat = 38
    /// 卡片内自由布局的内边距
    static let cardPadding: CGFloat = 14
    /// sheet / 浮层容器的内边距
    static let sheetPadding: CGFloat = 20
}

/// 圆角体系：小微章 6 / 控件徽标 7 / 卡片 10 / HUD 12 / 浮层 16。
enum Radius {
    static let small: CGFloat = 6
    static let badge: CGFloat = 7
    static let card: CGFloat = 10
    static let hud: CGFloat = 12
    static let overlay: CGFloat = 16
}

/// 动效体系：浮层弹入用 spring，选中/焦点切换用 0.15s 缓动；
/// AppKit 侧（NSAnimationContext）淡入/淡出统一走这两个时长。
enum Motion {
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func optional(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
    static var overlay: Animation? { optional(.spring(response: 0.3, dampingFraction: 0.85), reduceMotion: reduceMotion) }
    static var select: Animation? { optional(.easeInOut(duration: 0.15), reduceMotion: reduceMotion) }
    static var focus: Animation? { optional(.easeInOut(duration: 0.2), reduceMotion: reduceMotion) }
    static var press: Animation? { optional(.easeOut(duration: 0.1), reduceMotion: reduceMotion) }
    static let fadeInDuration: TimeInterval = 0.18
    static let fadeOutDuration: TimeInterval = 0.2
    /// 微提示出现 / 退场（「已保存」一类 toast）
    static let quickFade = Animation.easeIn(duration: 0.1)
    static let toastFade = Animation.easeOut(duration: 0.4)
    /// 实时电平表刷新
    static let meter = Animation.linear(duration: 0.08)
    static func meterAnimation(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : meter }
    static func selfCheck() -> Bool {
        meterAnimation(reduceMotion: true) == nil && meterAnimation(reduceMotion: false) != nil
            && optional(.default, reduceMotion: true) == nil
            && optional(.default, reduceMotion: false) != nil
    }
}

/// 深浅色自适应语义颜色：成功与主操作用 primary，待注意用 warning，失败与危险用 error。
enum Theme {
    struct Token: Sendable {
        let dark: UInt32
        let light: UInt32
        var darkAlpha: CGFloat = 1
        var lightAlpha: CGFloat = 1

        var nsColor: NSColor {
            let token = self
            return NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let hex = isDark ? token.dark : token.light
                return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                               green: CGFloat((hex >> 8) & 0xFF) / 255,
                               blue: CGFloat(hex & 0xFF) / 255,
                               alpha: isDark ? token.darkAlpha : token.lightAlpha)
            }
        }
    }

    static let surfaceToken = Token(dark: 0x0B0D13, light: 0xF8FAFC)
    static let surfaceCardToken = Token(dark: 0x12151E, light: 0xFFFFFF)
    static let surfaceElevatedToken = Token(dark: 0x1A1E2B, light: 0xF1F5F9)
    static let cardBorderToken = Token(dark: 0xFFFFFF, light: 0x0F172A, darkAlpha: 0.08, lightAlpha: 0.08)
    static let onSurfaceToken = Token(dark: 0xF1F5F9, light: 0x0F172A)
    static let secondaryToken = Token(dark: 0x94A3B8, light: 0x475569)
    static let primaryToken = Token(dark: 0x10B981, light: 0x047857)
    static let onPrimaryToken = Token(dark: 0x04130D, light: 0xFFFFFF)
    static let warningToken = Token(dark: 0xFBBF24, light: 0xB45309)
    static let errorToken = Token(dark: 0xF87171, light: 0xB91C1C)

    static let surface = Color(nsColor: surfaceToken.nsColor)
    static let surfaceCard = Color(nsColor: surfaceCardToken.nsColor)
    static let surfaceElevated = Color(nsColor: surfaceElevatedToken.nsColor)
    static let cardBorder = Color(nsColor: cardBorderToken.nsColor)
    static let onSurface = Color(nsColor: onSurfaceToken.nsColor)
    static let secondary = Color(nsColor: secondaryToken.nsColor)
    static let primary = Color(nsColor: primaryToken.nsColor)
    static let onPrimary = Color(nsColor: onPrimaryToken.nsColor)
    static let warning = Color(nsColor: warningToken.nsColor)
    static let error = Color(nsColor: errorToken.nsColor)

    /// 每个令牌在浅色与深色外观下都必须解析为各自的 sRGB 值。
    static func selfCheck() -> Bool {
        let tokens = [surfaceToken, surfaceCardToken, surfaceElevatedToken, cardBorderToken, onSurfaceToken,
                      secondaryToken, primaryToken, onPrimaryToken, warningToken, errorToken]
        return tokens.allSatisfy { token in
            resolvedHex(token, appearance: .darkAqua) == token.dark
                && resolvedHex(token, appearance: .aqua) == token.light
        }
    }

    private static func resolvedHex(_ token: Token, appearance name: NSAppearance.Name) -> UInt32? {
        var resolved: NSColor?
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            resolved = token.nsColor.usingColorSpace(.sRGB)
        }
        guard let resolved else { return nil }
        let channel = { (value: CGFloat) in UInt32((value * 255).rounded()) }
        return channel(resolved.redComponent) << 16 | channel(resolved.greenComponent) << 8
            | channel(resolved.blueComponent)
    }
}

extension View {
    /// 卡片表面：surfaceCard 或 surfaceElevated 底，cardBorder 1 pt 细描边。
    func themeCard(radius: CGFloat = Radius.card, elevated: Bool = false) -> some View {
        background(elevated ? Theme.surfaceElevated : Theme.surfaceCard,
                   in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1))
    }
}

/// 所有可关闭 Sheet 共用的右上角关闭按钮，Esc 等同点击。
struct SheetCloseButton: View {
    var help = "关闭"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.secondary)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help(help)
        .accessibilityLabel("关闭")
    }
}

/// Sheet 标题栏：左侧标题，右侧统一关闭按钮。
struct SheetHeader: View {
    let title: String
    var titleFont: Font = .headline
    var closeHelp = "关闭"
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.intra) {
            Text(title)
                .font(titleFont)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            SheetCloseButton(help: closeHelp, action: onClose)
        }
    }
}

/// 每页正文上方的标题与简短说明，避免占用 macOS 工具栏玻璃区域。
struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.title2.weight(.semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// 设置页统一骨架：页头与正文同属一个滚动区域。
struct SettingsPageLayout<Header: View, Content: View>: View {
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.section) {
                header
                content
            }
            .padding(Spacing.page)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.surface)
        .modifier(HideTopScrollEdgeEffect())
    }
}

/// macOS 26 会在标题栏下为滚动内容自动叠加大面积毛玻璃，隐藏后正文保持清晰。
private struct HideTopScrollEdgeEffect: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.scrollEdgeEffectHidden(for: .top)
        } else {
            content
        }
    }
}
