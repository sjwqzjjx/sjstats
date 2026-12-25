import AppKit
import SJStatsCore

/// 把菜单栏内容直接画成模板位图：CPU｜GPU｜MEM｜SSD｜↑↓网速｜IP 所在地。
///
/// 网速几乎每秒都在变，菜单栏每秒都要重画。用离屏 SwiftUI 视图（NSHostingView + cacheDisplay）
/// 每次都要走一遍布局与图层渲染，占了常驻 CPU 的大头；这里改用 AppKit 文字绘制，布局固定、开销小。
/// 只用黑色与透明度，由系统按菜单栏外观着色；不画背景，点击高亮由状态栏按钮负责。
@MainActor
enum StatusBarRenderer {
    static let height: CGFloat = 22
    static let horizontalPadding: CGFloat = 4
    static let networkWidth: CGFloat = 58
    static let networkLeading: CGFloat = 4
    static let dividerPadding: CGFloat = 2
    static let locationPadding: CGFloat = 2
    /// 所在地按文字宽度排版，过长时截断，避免挤占菜单栏。
    static let locationMaxWidth: CGFloat = 80

    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    private static let labelFont = NSFont.systemFont(ofSize: 7, weight: .medium)
    private static let networkFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)

    /// 使用率与温度合并时需要更宽的格子；风扇转速可达 4 位数、电量可达 100%，单独加宽。
    static func width(of metric: StatusBarContent.Metric) -> CGFloat {
        metric.isWide ? 58 : (metric.id == "FAN" || metric.id == "BAT" ? 36 : 32)
    }

    static func width(ofLocation lines: [String]) -> CGFloat {
        let text = lines.map { ceil(attributed($0, font: networkFont, alpha: 1).size().width) }.max() ?? 0
        return min(text, locationMaxWidth) + locationPadding * 2
    }

    static func size(of content: StatusBarContent) -> NSSize {
        var width = horizontalPadding * 2 + content.metrics.map(width(of:)).reduce(0, +)
        let segments = content.metrics.count + (content.network == nil ? 0 : 1) + (content.location == nil ? 0 : 1)
        width += CGFloat(max(0, segments - 1)) * (1 + dividerPadding * 2)
        if content.network != nil { width += networkLeading + networkWidth }
        if let location = content.location { width += Self.width(ofLocation: location) }
        return NSSize(width: width, height: height)
    }

    static func image(for content: StatusBarContent, scale: CGFloat) -> NSImage? {
        let size = size(of: content)
        guard size.width > horizontalPadding * 2,
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: Int((size.width * scale).rounded(.up)),
                  pixelsHigh: Int((size.height * scale).rounded(.up)),
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
              )
        else { return nil }
        // 先设定点尺寸再创建上下文，上下文才会按 scale 换算点与像素。
        bitmap.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        // 翻转坐标系，按从上到下排版。
        context.cgContext.translateBy(x: 0, y: size.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        let flipped = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        NSGraphicsContext.current = flipped
        draw(content)
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        image.isTemplate = true
        return image
    }

    private static func draw(_ content: StatusBarContent) {
        var x = horizontalPadding
        for (index, metric) in content.metrics.enumerated() {
            if index > 0 { x = drawDivider(at: x) }
            drawMetric(metric, x: x)
            x += width(of: metric)
        }
        if let network = content.network {
            if !content.metrics.isEmpty { x = drawDivider(at: x) }
            drawNetwork(upload: network.upload, download: network.download, x: x + networkLeading)
            x += networkLeading + networkWidth
        }
        if let location = content.location {
            if !content.metrics.isEmpty || content.network != nil { x = drawDivider(at: x) }
            drawLocation(location, x: x)
        }
    }

    private static func drawMetric(_ metric: StatusBarContent.Metric, x: CGFloat) {
        let width = width(of: metric)
        let valueHeight = lineHeight(valueFont)
        let labelHeight = lineHeight(labelFont)
        // 与原先 SwiftUI 布局一致：两行间距 -2，整体垂直居中。
        let top = (height - (valueHeight + labelHeight - 2)) / 2
        drawCentered(metric.value, font: valueFont, alpha: 1, x: x, width: width, y: top)
        drawCentered(metric.label, font: labelFont, alpha: 0.75, x: x, width: width, y: top + valueHeight - 2)
    }

    private static func drawNetwork(upload: String, download: String, x: CGFloat) {
        let line = lineHeight(networkFont)
        let top = (height - (line * 2 - 1)) / 2
        let rect = { (y: CGFloat) in NSRect(x: x, y: y, width: networkWidth, height: line) }
        attributed("↑ " + upload, font: networkFont, alpha: 1).draw(with: rect(top), options: .usesLineFragmentOrigin)
        attributed("↓ " + download, font: networkFont, alpha: 1)
            .draw(with: rect(top + line - 1), options: .usesLineFragmentOrigin)
    }

    /// 与网速同样的字号与行距；只有一行时垂直居中。
    private static func drawLocation(_ lines: [String], x: CGFloat) {
        let line = lineHeight(networkFont)
        let count = CGFloat(lines.count)
        let top = (height - (line * count - (count - 1))) / 2
        let textWidth = width(ofLocation: lines) - locationPadding * 2
        for (index, text) in lines.enumerated() {
            drawCentered(
                text, font: networkFont, alpha: 1,
                x: x + locationPadding, width: textWidth, y: top + CGFloat(index) * (line - 1)
            )
        }
    }

    private static func drawDivider(at x: CGFloat) -> CGFloat {
        let lineX = x + dividerPadding
        NSColor.black.withAlphaComponent(0.3).setFill()
        NSRect(x: lineX, y: (height - 12) / 2, width: 1, height: 12).fill()
        return lineX + 1 + dividerPadding
    }

    private static func drawCentered(_ text: String, font: NSFont, alpha: CGFloat, x: CGFloat, width: CGFloat, y: CGFloat) {
        let string = attributed(text, font: font, alpha: alpha)
        let textWidth = min(width, ceil(string.size().width))
        string.draw(
            with: NSRect(x: x + (width - textWidth) / 2, y: y, width: textWidth, height: lineHeight(font)),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
    }

    private static func attributed(_ text: String, font: NSFont, alpha: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: NSColor.black.withAlphaComponent(alpha),
            .paragraphStyle: paragraph,
        ])
    }

    private static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }
}
