import AppKit
import SJStatsCore
import SwiftUI

/// 全局颜色与尺寸常量。
enum Theme {
    static let popoverWidth: CGFloat = 380
    static let cardRadius: CGFloat = 12
    static let cardPadding: CGFloat = 12

    static let cpu = Color.blue
    static let cpuSystem = Color.red
    static let gpu = Color.purple
    static let memoryApp = Color.green
    static let memoryWired = Color.orange
    static let memoryCompressed = Color.purple
    static let download = Color.cyan
    static let upload = Color.orange
    static let disk = Color.indigo
    static let track = Color.primary.opacity(0.08)

    /// 面板背景：浅色时比卡片更白，深色时比卡片更暗，形成清晰层次。
    static let panelBackground = adaptive(light: NSColor(white: 0.995, alpha: 1), dark: NSColor(white: 0.13, alpha: 1))
    /// 卡片背景：浅色为淡灰，深色为稍亮的灰。
    static let cardBackground = adaptive(
        light: NSColor(red: 0.955, green: 0.96, blue: 0.97, alpha: 1),
        dark: NSColor(white: 0.19, alpha: 1)
    )
    /// 卡片边框。
    static let cardBorder = Color.primary.opacity(0.07)
    /// 选中的页签：浅色为白底，深色为更亮的灰。
    static let selectedTab = adaptive(light: .white, dark: NSColor(white: 0.27, alpha: 1))

    /// 按当前外观（浅色 / 深色）取色。
    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    static func coreColor(_ kind: CoreKind) -> Color {
        switch kind {
        case .superCore: Color.blue
        case .performance: Color.blue.opacity(0.6)
        case .efficiency, .unknown: Color.blue.opacity(0.35)
        }
    }

    static func coreName(_ kind: CoreKind) -> String {
        switch kind {
        case .superCore: L("超大核")
        case .performance: L("性能核")
        case .efficiency: L("能效核")
        case .unknown: L("核心")
        }
    }

    /// 温度着色：低于 70°C 正常，70–90°C 偏高，90°C 以上过热。
    static func temperatureColor(_ celsius: Double?) -> Color {
        guard let celsius else { return .secondary }
        if celsius >= 90 { return .red }
        if celsius >= 70 { return .orange }
        return .green
    }

    static func thermal(_ level: ThermalLevel) -> (text: String, color: Color) {
        switch level {
        case .nominal: (L("正常"), .green)
        case .fair: (L("偏高"), .yellow)
        case .serious: (L("严重"), .orange)
        case .critical: (L("危急"), .red)
        }
    }

    static func pressure(_ level: MemoryPressureLevel) -> (text: String, color: Color) {
        switch level {
        case .normal: (L("正常"), .green)
        case .warning: (L("警告"), .orange)
        case .critical: (L("严重"), .red)
        }
    }
}
