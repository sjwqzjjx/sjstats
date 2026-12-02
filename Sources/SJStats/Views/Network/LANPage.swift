import AppKit
import SJStatsCore
import SwiftUI

/// 局域网页：本机网络信息、在线设备、与各设备之间的连接与流量。
struct LANPage: View {
    let store: MonitorStore
    @State private var sortOrder = [KeyPathComparator(\LANDevice.ipValue)]
    @State private var scanMessage: String?

    var body: some View {
        let snapshot = store.lanSnapshot
        VStack(spacing: 0) {
            header(snapshot)
            Divider()
            if snapshot.timestamp == .distantPast {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if snapshot.network == nil {
                ContentUnavailableView(L("未连接局域网"), systemImage: "wifi.slash")
            } else {
                table(snapshot.devices.sorted(using: sortOrder))
            }
        }
        .navigationTitle(L("局域网"))
    }

    private func header(_ snapshot: LANSnapshot) -> some View {
        HStack(alignment: .center, spacing: 18) {
            if let network = snapshot.network {
                InfoItem(title: L("网卡"), value: network.interfaceName)
                InfoItem(title: L("本机 IP"), value: network.address)
                InfoItem(title: L("子网"), value: network.subnet?.description ?? network.netmask)
                InfoItem(title: L("网关"), value: network.router ?? "—")
                InfoItem(title: L("设备"), value: String(snapshot.devices.count))
            }
            Spacer()
            if let scanMessage {
                Text(scanMessage).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Button {
                Task {
                    let succeeded = await store.scanLAN()
                    scanMessage = succeeded ? nil : L("网段过大或网络不可用，无法扫描")
                }
            } label: {
                if store.isScanningLAN {
                    ProgressView().controlSize(.small)
                } else {
                    GlyphLabel(title: L("扫描局域网"), glyph: .search, size: 13)
                }
            }
            .disabled(store.isScanningLAN || snapshot.network == nil)
            .help(L("向本网段的每个地址发送一个探测包，发现未出现在列表中的设备"))
        }
        .padding(14)
    }

    private func table(_ devices: [LANDevice]) -> some View {
        Table(devices, sortOrder: $sortOrder) {
            TableColumn(L("设备"), value: \.displayName) { device in
                HStack(spacing: 8) {
                    GlyphImage(glyph: device.isGateway ? .lan : (device.isThisMac ? .system : .application), size: 16)
                        .foregroundStyle(device.isGateway ? Color.blue : .secondary)
                    Text(device.displayName).lineLimit(1)
                    if device.isGateway { Badge(text: L("网关"), color: .blue) }
                    if device.isThisMac { Badge(text: L("本机"), color: .green) }
                    if device.isRandomMAC { Badge(text: L("随机 MAC"), color: .secondary) }
                }
            }
            .width(min: 220, ideal: 300)
            TableColumn("IP", value: \.ipValue) { Text($0.ip).monospacedDigit() }.width(min: 110, ideal: 130)
            TableColumn("MAC", value: \.macText) { Text($0.macText).monospacedDigit().foregroundStyle(.secondary) }
                .width(min: 130, ideal: 150)
            TableColumn(L("连接"), value: \.connections) { Text(String($0.connections)).monospacedDigit() }.width(50)
            TableColumn(L("已收"), value: \.received) { Text(Format.bytes($0.received)).monospacedDigit() }.width(76)
            TableColumn(L("已发"), value: \.sent) { Text(Format.bytes($0.sent)).monospacedDigit() }.width(76)
        }
    }
}

private struct InfoItem: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .medium).monospacedDigit())
        }
    }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 3).fill(color.opacity(0.12)))
    }
}

extension LANDevice {
    var displayName: String {
        if let hostName { return hostName }
        if isThisMac { return Host.current().localizedName ?? L("本机") }
        return isGateway ? L("路由器") : L("未知设备")
    }

    var macText: String { mac ?? "—" }
}
