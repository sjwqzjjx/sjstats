import SJStatsCore
import SwiftUI

/// 概览页：CPU、占用最高、内存、网络、磁盘。
struct OverviewView: View {
    let store: MonitorStore
    let onShowProcesses: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            CPUCard(store: store)
            TopUsageCard(snapshot: store.processSnapshot, onShowAll: onShowProcesses)
            HStack(alignment: .top, spacing: 10) {
                MemoryCard(memory: store.snapshot.memory) { CleanupWindow.shared.show(store: store, page: .memory) }
                NetworkCard(store: store)
            }
            // 行高取两张卡片中较高者，两张卡片随之等高。
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 10) {
                DiskCard(disk: store.snapshot.disk) { CleanupWindow.shared.show(store: store, page: .disk) }
                SensorsCard(sensors: store.snapshot.sensors)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 大号数字 + 可选的小号后缀。
struct BigValue: View {
    let value: String
    var suffix: String?
    var color: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
            if let suffix {
                Text(suffix)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
