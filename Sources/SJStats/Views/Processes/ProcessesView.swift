import SJStatsCore
import SwiftUI

/// 待确认的结束操作。
struct TerminationRequest: Identifiable {
    enum Target {
        case group(ProcessGroup)
        case process(ProcessEntry)
    }

    let id = UUID()
    let target: Target
    let mode: ProcessTerminator.Mode

    var name: String {
        switch target {
        case let .group(group): group.name
        case let .process(entry): entry.name
        }
    }
}

/// 进程页：类别筛选、可排序列表、展开子进程、结束进程。
struct ProcessesView: View {
    static let listHeight: CGFloat = 520

    let store: MonitorStore
    @State private var category: ProcessCategory? = .app
    @State private var sort: ProcessSort = .cpu
    @State private var expanded: Set<String> = []
    @State private var request: TerminationRequest?
    @State private var failure: String?

    var body: some View {
        let snapshot = store.processSnapshot
        let effectiveSort = sort == .gpu && !snapshot.gpuAvailable ? .cpu : sort
        let groups = ProcessListQuery(category: category, sort: effectiveSort).apply(to: snapshot.groups)
        VStack(spacing: 10) {
            CategoryChips(selection: $category, snapshot: snapshot)
            VStack(spacing: 0) {
                ProcessHeader(sort: $sort, showsGPU: snapshot.gpuAvailable)
                Divider()
                if snapshot.timestamp == .distantPast {
                    ProgressView().controlSize(.small).frame(maxHeight: .infinity)
                } else {
                    list(groups, showsGPU: snapshot.gpuAvailable)
                }
            }
            .frame(height: Self.listHeight)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .fill(Theme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(Theme.cardBorder)
            )
            .overlay(alignment: .bottom) { banner.padding(8) }
        }
    }

    private func list(_ groups: [ProcessGroup], showsGPU: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(groups) { group in
                    ProcessGroupRow(
                        group: group,
                        showsGPU: showsGPU,
                        isExpanded: expanded.contains(group.id),
                        onToggle: { toggle(group.id) },
                        onTerminate: { mode in request = TerminationRequest(target: .group(group), mode: mode) }
                    )
                    if expanded.contains(group.id), group.processes.count > 1 {
                        ForEach(group.processes) { entry in
                            ProcessEntryRow(entry: entry, showsGPU: showsGPU) { mode in
                                request = TerminationRequest(target: .process(entry), mode: mode)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let request {
            ConfirmBanner(request: request, onCancel: { self.request = nil }, onConfirm: { perform(request) })
        } else if let failure {
            FailureBanner(message: failure) { self.failure = nil }
        }
    }

    private func toggle(_ id: String) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
    }

    private func perform(_ request: TerminationRequest) {
        self.request = nil
        let result: ProcessTerminator.Failure? = switch request.target {
        case let .group(group): ProcessTerminator.terminate(group, mode: request.mode)
        case let .process(entry): ProcessTerminator.terminate(entry, mode: request.mode)
        }
        failure = result?.message
    }
}

private struct CategoryChips: View {
    @Binding var selection: ProcessCategory?
    let snapshot: ProcessSnapshot

    private let options: [(title: String, category: ProcessCategory?)] = [
        (L("应用"), .app), (L("命令行"), .commandLine), (L("系统"), .system), (L("全部"), nil),
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.title) { option in
                let isSelected = selection == option.category
                Button {
                    selection = option.category
                } label: {
                    HStack(spacing: 4) {
                        Text(option.title)
                        Text("\(snapshot.count(of: option.category))").monospacedDigit().opacity(0.7)
                    }
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(isSelected ? Color.accentColor.opacity(0.15) : Theme.track))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ProcessHeader: View {
    @Binding var sort: ProcessSort
    let showsGPU: Bool

    var body: some View {
        HStack(spacing: 0) {
            column(L("名称"), .name).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 46)
            column("CPU", .cpu).frame(width: ProcessColumns.cpu, alignment: .trailing)
            if showsGPU {
                column("GPU", .gpu).frame(width: ProcessColumns.gpu, alignment: .trailing)
                    .help(L("GPU 占用：两次采样之间该进程占用 GPU 的时间比例，口径与活动监视器的“% GPU”一致"))
            }
            column(L("内存"), .memory).frame(width: ProcessColumns.memory, alignment: .trailing)
            Spacer().frame(width: ProcessColumns.menu)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, ProcessColumns.horizontalPadding)
        .padding(.vertical, 7)
    }

    private func column(_ title: String, _ value: ProcessSort) -> some View {
        Button {
            sort = value
        } label: {
            HStack(spacing: 2) {
                Text(title)
                if sort == value {
                    Image(systemName: value == .name ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(sort == value ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("按%@排序", title))
    }
}

/// 列宽常量，表头与行共用。
enum ProcessColumns {
    static let cpu: CGFloat = 52
    static let gpu: CGFloat = 50
    static let memory: CGFloat = 66
    static let menu: CGFloat = 26
    static let horizontalPadding: CGFloat = 10
}

private struct ConfirmBanner: View {
    let request: TerminationRequest
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        let isForce = request.mode == .force
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(isForce ? L("强制结束“%@”？未保存的数据会丢失", request.name) : L("结束“%@”？", request.name))
                .font(.system(size: 12))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button(L("取消"), action: onCancel)
            Button(isForce ? L("强制结束") : L("结束"), role: .destructive, action: onConfirm)
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
        .controlSize(.small)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }
}

private struct FailureBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
            Text(message).font(.system(size: 12)).lineLimit(2)
            Spacer(minLength: 4)
            Button(L("好"), action: onDismiss).controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        .task {
            try? await Task.sleep(for: .seconds(5))
            onDismiss()
        }
    }
}
