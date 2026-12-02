import SwiftUI

/// 应用图标；没有路径时显示齿轮。
struct ProcessIcon: View {
    let path: String?
    var appPid: Int32?
    var size: CGFloat = 22

    var body: some View {
        Group {
            if let path {
                Image(nsImage: IconCache.shared.icon(for: path, appPid: appPid))
                    .resizable()
                    .interpolation(.high)
            } else {
                GlyphImage(glyph: .system, size: size * 0.8)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
