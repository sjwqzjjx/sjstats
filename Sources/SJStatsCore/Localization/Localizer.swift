import Foundation
import os

/// 设置中的语言选项。
public enum AppLanguage: String, Sendable, Equatable, Codable, CaseIterable, Identifiable {
    case system
    case chinese
    case english

    public var id: String { rawValue }
}

/// 实际使用的界面语言。
public enum ResolvedLanguage: Sendable, Equatable {
    case chinese
    case english
}

/// 运行时可切换的轻量本地化：以中文原文为键，英文查表，缺失时退回原文。
public enum Localizer {
    /// 仅用于测试：在当前任务范围内覆盖语言，不影响全局设置。
    @TaskLocal public static var override: ResolvedLanguage?

    private static let storage = OSAllocatedUnfairLock(initialState: ResolvedLanguage.chinese)

    public static var language: ResolvedLanguage {
        get { override ?? storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }

    /// 与界面语言一致的区域，用于格式化日期，避免英文界面里出现中文日期。
    public static var locale: Locale {
        Locale(identifier: language == .english ? "en_US" : "zh_CN")
    }

    /// “跟随系统”时按首选语言判断：以 zh 开头用中文，否则英文。
    public static func resolve(
        _ setting: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> ResolvedLanguage {
        switch setting {
        case .chinese: return .chinese
        case .english: return .english
        case .system:
            return preferredLanguages.first?.hasPrefix("zh") == true ? .chinese : .english
        }
    }

    public static func text(_ key: String) -> String {
        switch language {
        case .chinese: key
        case .english: EnglishStrings.table[key] ?? key
        }
    }
}

/// 取当前语言的界面文字。
public func L(_ key: String) -> String {
    Localizer.text(key)
}

/// 带参数的界面文字：依次替换译文中的 `%@`。
public func L(_ key: String, _ arguments: String...) -> String {
    let parts = Localizer.text(key).components(separatedBy: "%@")
    var result = parts.first ?? ""
    for (index, part) in parts.dropFirst().enumerated() {
        result += (index < arguments.count ? arguments[index] : "") + part
    }
    return result
}
