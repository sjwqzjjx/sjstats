import SJStatsCore
import SwiftUI

/// 内存优化页：说明内存状态，并在需要时退出占用多的应用。
/// 不提供“一键释放内存”：macOS 会把空闲内存用作缓存，强行清空只会让系统重新读盘。
struct MemoryCleanupView: View {
    let model: MemoryCleanupModel
    @State private var confirmingQuit = false
    @State private var forceTarget: ProcessGroup?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let memory = model.store.snapshot.memory {
                        AssessmentBanner(assessment: MemoryAdvisor.assess(memory))
                        MemoryStatsGrid(memory: memory)
                    }
                    if case let .done(result) = model.phase {
                        QuitResultBanner(result: result, onForceQuit: { forceTarget = $0 }, onClose: model.dismissResult)
                    }
                    appList
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .onAppear { model.setVisible(true) }
        .onDisappear { model.setVisible(false) }
        .confirmationDialog(
            L("退出 %@ 个应用？", String(model.selectedGroups.count)), isPresented: $confirmingQuit
        ) {
            Button(L("退出所选")) { model.quitSelected() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("应用会正常退出，有未保存的文档时会先提示你保存。"))
        }
        .confirmationDialog(
            L("强制退出“%@”？", forceTarget?.name ?? ""),
            isPresented: Binding(get: { forceTarget != nil }, set: { if !$0 { forceTarget = nil } })
        ) {
            Button(L("强制退出"), role: .destructive) {
                if let target = forceTarget { model.forceQuit(target) }
                forceTarget = nil
            }
            Button(L("取消"), role: .cancel) { forceTarget = nil }
        } message: {
            Text(L("未保存的内容会丢失。"))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L("内存优化")).font(.system(size: 17, weight: .semibold))
            Text(L("macOS 会把空闲内存用作缓存，“清理内存”通常适得其反；压力升高时，退出不用的应用才真正有效。"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var appList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("占用内存最多的应用")).font(.system(size: 12, weight: .semibold))
            let candidates = model.candidates
            VStack(spacing: 0) {
                if model.store.processSnapshot.timestamp == .distantPast {
                    ProgressView().controlSize(.small).padding(20)
                } else if candidates.isEmpty {
                    Text(L("没有可以退出的应用")).font(.system(size: 12)).foregroundStyle(.secondary).padding(20)
                } else {
                    ForEach(candidates) { group in
                        AppQuitRow(group: group, isSelected: model.isSelected(group)) { model.toggle(group) }
                        if group.id != candidates.last?.id { Divider().padding(.leading, 40) }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.cardBorder))
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("已选 %@ 个应用 · 约 %@", String(model.selectedGroups.count), Format.bytes(model.selectedBytes)))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                Text(L("系统核心服务与其他用户的应用不在列表中"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isWaiting {
                ProgressView().controlSize(.small)
                Text(L("等待应用退出…")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Button(L("退出所选")) { confirmingQuit = true }
                .buttonStyle(.borderedProminent)
                .disabled(model.isWaiting || model.selectedGroups.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

private struct AssessmentBanner: View {
    let assessment: MemoryAssessment

    var body: some View {
        let color = Self.color(assessment.verdict)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: Self.symbol(assessment.verdict))
                .font(.system(size: 18))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 3) {
                Text(assessment.title).font(.system(size: 13, weight: .semibold))
                Text(assessment.advice).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(color.opacity(0.1)))
    }

    private static func color(_ verdict: MemoryVerdict) -> Color {
        switch verdict {
        case .relaxed: .green
        case .swapping: .blue
        case .warning: .orange
        case .critical: .red
        }
    }

    private static func symbol(_ verdict: MemoryVerdict) -> String {
        switch verdict {
        case .relaxed: "checkmark.circle.fill"
        case .swapping: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }
}

private struct MemoryStatsGrid: View {
    let memory: MemoryUsage

    var body: some View {
        let pressure = Theme.pressure(memory.pressureLevel)
        HStack(spacing: 10) {
            StatTile(title: L("已用"), value: Format.bytes(memory.used),
                     detail: L("共 %@", Format.bytes(memory.total)))
            StatTile(title: L("内存压力"), value: Format.percent(memory.pressure),
                     detail: pressure.text, detailColor: pressure.color)
            StatTile(title: L("已压缩"), value: Format.bytes(memory.compressed), detail: L("压缩后存放的内存"))
            StatTile(title: L("已使用交换"), value: Format.bytes(memory.swapUsed), detail: L("写到磁盘的内存"))
            StatTile(title: L("文件缓存"), value: Format.bytes(memory.fileCache), detail: L("需要时系统自动回收"))
        }
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let detail: String
    var detailColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail).font(.system(size: 10)).foregroundStyle(detailColor).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.cardBorder))
    }
}

private struct AppQuitRow: View {
    let group: ProcessGroup
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { isSelected }, set: { _ in onToggle() })) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
            ProcessIcon(path: group.iconPath, appPid: group.appPid, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).font(.system(size: 12)).lineLimit(1)
                Text(L("%@ 个进程", String(group.processes.count)))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Format.bytes(group.memory ?? 0)).font(.system(size: 12).monospacedDigit())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
    }
}

/// 退出结果：已请求退出的应用、内存前后对比、仍在运行的应用（可强制退出）。
private struct QuitResultBanner: View {
    let result: MemoryCleanupModel.QuitResult
    let onForceQuit: (ProcessGroup) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("已请求退出 %@ 个应用", String(result.requested.count)))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(L("关闭"), action: onClose).buttonStyle(.link)
            }
            if let change = changeText {
                Text(change).font(.system(size: 12).monospacedDigit())
            }
            ForEach(result.failures, id: \.self) { failure in
                Text(failure).font(.system(size: 11)).foregroundStyle(.orange)
            }
            ForEach(result.stillRunning) { group in
                HStack {
                    Text(L("“%@”仍在运行，可能在等待保存文档", group.name))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("强制退出")) { onForceQuit(group) }.controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Color.accentColor.opacity(0.07)))
    }

    private var changeText: String? {
        guard let before = result.before, let after = result.after else { return nil }
        let base = L("已用内存 %@ → %@", Format.bytes(before.used), Format.bytes(after.used))
        guard before.used > after.used else { return base }
        return base + L("（减少 %@）", Format.bytes(before.used - after.used))
    }
}
