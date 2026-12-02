import AppKit
import SwiftUI

/// 界面功能图标（24pt 网格，模板图，随前景色着色）。
enum Glyph: String, CaseIterable {
    case activity, alerts, application, battery, connections, cpu, destination, disk, download
    case fan, filter, gpu, health, info, lan, lock, memory, more, network, overview, ports, power
    case processes, quit, refresh, search, settings, sort, system, temperature, terminal, topology
    case upload, uptime
    case allProcesses = "all-processes"
    case chevronRight = "chevron-right"

    /// 资源缺失（例如直接运行命令行调试版）时退回的 SF Symbol。
    var fallbackSymbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.33percent"
        case .processes: "list.bullet"
        case .network: "globe"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .allProcesses: "list.bullet.rectangle"
        case .quit: "power"
        case .more: "ellipsis"
        case .chevronRight: "chevron.right"
        case .lock: "lock.fill"
        case .application: "square.grid.2x2"
        case .connections: "point.3.connected.trianglepath.dotted"
        case .ports: "rectangle.connected.to.line.below"
        case .destination: "point.topleft.down.to.point.bottomright.curvepath"
        case .activity: "waveform.path.ecg"
        case .health: "checkmark.shield"
        case .download: "arrow.down"
        case .upload: "arrow.up"
        case .temperature: "thermometer.medium"
        case .gpu: "rectangle.3.group"
        case .power: "bolt"
        case .fan: "fanblades"
        case .battery: "battery.75percent"
        case .settings: "gearshape"
        case .alerts: "bell"
        case .uptime: "clock"
        case .search: "magnifyingglass"
        case .sort: "arrow.up.arrow.down"
        case .filter: "line.3.horizontal.decrease"
        case .refresh: "arrow.clockwise"
        case .info: "info.circle"
        case .system: "gearshape.2"
        case .terminal: "terminal"
        case .lan: "network"
        case .topology: "point.3.filled.connected.trianglepath.dotted"
        }
    }

    /// 从应用包 Resources/Glyphs 加载 1x 与 2x 两档 PNG。
    @MainActor var image: NSImage? { GlyphCache.shared.image(for: self) }
}

@MainActor
private final class GlyphCache {
    static let shared = GlyphCache()
    private var images: [Glyph: NSImage] = [:]
    private var missing: Set<Glyph> = []

    func image(for glyph: Glyph) -> NSImage? {
        if let cached = images[glyph] { return cached }
        if missing.contains(glyph) { return nil }
        let image = NSImage(size: NSSize(width: 24, height: 24))
        for suffix in ["", "@2x"] {
            guard let url = Bundle.main.url(forResource: glyph.rawValue + suffix, withExtension: "png", subdirectory: "Glyphs"),
                  let rep = NSImageRep(contentsOf: url)
            else { continue }
            rep.size = NSSize(width: 24, height: 24)
            image.addRepresentation(rep)
        }
        guard !image.representations.isEmpty else {
            missing.insert(glyph)
            return nil
        }
        image.isTemplate = true
        images[glyph] = image
        return image
    }
}

/// 显示功能图标；跟随 foregroundStyle 着色。
struct GlyphImage: View {
    let glyph: Glyph
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let image = glyph.image {
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high)
            } else {
                Image(systemName: glyph.fallbackSymbol).resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 用功能图标作为 Label 的图标。
struct GlyphLabel: View {
    let title: String
    let glyph: Glyph
    var size: CGFloat = 15

    var body: some View {
        Label { Text(title) } icon: { GlyphImage(glyph: glyph, size: size) }
    }
}
