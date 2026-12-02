import Foundation
import Testing
@testable import SJStatsCore

/// 用 TaskLocal 覆盖语言，避免并行测试之间互相影响。
@Suite("本地化")
struct LocalizationTests {
    @Test("中文直接返回原文，英文查表")
    func lookup() {
        Localizer.$override.withValue(.english) { #expect(L("概览") == "Overview") }
        Localizer.$override.withValue(.chinese) { #expect(L("概览") == "概览") }
    }

    @Test("带参数的格式化键")
    func format() {
        Localizer.$override.withValue(.english) { #expect(L("%@ 个进程", "3") == "3 processes") }
        Localizer.$override.withValue(.chinese) { #expect(L("%@ 个进程", "3") == "3 个进程") }
    }

    @Test("表中没有的键退回原文")
    func fallback() {
        Localizer.$override.withValue(.english) { #expect(L("这是一个不存在的键") == "这是一个不存在的键") }
    }

    @Test("跟随系统：首选语言以 zh 开头时用中文，否则英文")
    func resolveSystem() {
        #expect(Localizer.resolve(.system, preferredLanguages: ["zh-Hans-CN"]) == .chinese)
        #expect(Localizer.resolve(.system, preferredLanguages: ["en-US", "zh-Hans"]) == .english)
        #expect(Localizer.resolve(.system, preferredLanguages: []) == .english)
        #expect(Localizer.resolve(.english, preferredLanguages: ["zh-Hans"]) == .english)
        #expect(Localizer.resolve(.chinese, preferredLanguages: ["en"]) == .chinese)
    }

    @Test("核心库的用户可见文字随语言切换")
    func coreStrings() {
        Localizer.$override.withValue(.english) {
            #expect(Format.uptime(3 * 86_400 + 18 * 3_600) == "3 d 18 h")
            #expect(Format.uptime(42 * 60) == "42 min")
            #expect(MenuBarItem.fan.title == "Fan speed")
        }
    }

    @Test("英文对照表没有重复的键（字典字面量重复键会在运行时崩溃）")
    func noDuplicateKeys() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SJStatsCore/Localization/EnglishStrings.swift")
        let text = try String(contentsOf: file, encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"^\s*"((?:[^"\\]|\\.)*)":"#, options: .anchorsMatchLines)
        let keys = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
        let duplicates = Dictionary(grouping: keys, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(keys.count > 100)
        #expect(duplicates.isEmpty, "重复的键：\(duplicates.joined(separator: "、"))")
    }

    @Test("源码中所有 L(\"…\") 的键都有英文翻译")
    func everyKeyIsTranslated() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let pattern = try NSRegularExpression(pattern: #"\bL\("((?:[^"\\]|\\.)*)""#)
        var missing: [String] = []
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(!files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let key = String(text[range]).replacingOccurrences(of: #"\""#, with: "\"")
                if EnglishStrings.table[key] == nil { missing.append("\(file.lastPathComponent): \(key)") }
            }
        }
        #expect(missing.isEmpty, "缺少英文翻译：\(missing.joined(separator: "；"))")
    }
}

@Suite("外观、语言与风扇设置")
struct AppearancePreferencesTests {
    @Test("默认跟随系统；旧设置缺少字段时回落默认值")
    func defaults() throws {
        let decoded = try JSONDecoder().decode(Preferences.self, from: Data(#"{"sampleInterval": 2}"#.utf8))
        #expect(decoded.language == .system)
        #expect(decoded.appearance == .system)
        #expect(decoded.showPublicIP, "公网 IP 默认显示")
    }

    @Test("编码往返")
    func roundTrip() throws {
        var preferences = Preferences.default
        preferences.language = .english
        preferences.appearance = .dark
        preferences.menuBarItems = [.cpu, .fan]
        let decoded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
        #expect(decoded == preferences)
        #expect(decoded.menuBarItems == [.cpu, .fan])
    }

    @Test("风扇转速按实际整数显示，不缩写", arguments: [(998.6, "999"), (1_000, "1000"), (3_625, "3625"), (-5, "0")])
    func rpm(rpm: Double, expected: String) {
        #expect(Format.rpm(rpm) == expected)
    }
}
