import SJStatsCore
import SwiftUI

/// 连接页：全部活跃连接，可搜索、筛选协议、隐藏回环、按列排序。
struct NetworkConnectionsPage: View {
    enum ProtocolFilter: String, CaseIterable, Identifiable {
        case all = "ALL", tcp = "TCP", udp = "UDP"
        var id: String { rawValue }
        var title: String { self == .all ? L("全部") : rawValue }
    }

    let snapshot: NetworkActivitySnapshot
    @State private var query = ""
    @State private var showsLoopback = false
    @State private var protocolFilter: ProtocolFilter = .all
    @State private var sortOrder = [KeyPathComparator(\ConnectionInfo.downloadRate, order: .reverse)]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField(L("搜索应用或地址"), text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                Picker(L("协议"), selection: $protocolFilter) {
                    ForEach(ProtocolFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
                Toggle(L("显示本机回环"), isOn: $showsLoopback).toggleStyle(.checkbox)
                Spacer()
                Text(L("%@ 个连接", String(rows.count))).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(12)
            Table(rows, sortOrder: $sortOrder) {
                TableColumn(L("应用"), value: \.appName) { item in
                    HStack(spacing: 6) {
                        ProcessIcon(path: item.app?.iconPath, appPid: item.app?.appPid, size: 16)
                        Text(item.appName).lineLimit(1)
                    }
                }
                .width(min: 140, ideal: 170)
                TableColumn(L("协议"), value: \.protocolText).width(44)
                TableColumn(L("本地"), value: \.localText).width(min: 120, ideal: 150)
                TableColumn(L("远端"), value: \.remoteText) { item in
                    HStack(spacing: 5) {
                        Text(item.remoteText).lineLimit(1)
                        if let scope = item.record.remote?.scope { ScopeBadge(scope: scope) }
                    }
                }
                .width(min: 160, ideal: 220)
                TableColumn(L("状态"), value: \.stateText).width(min: 70, ideal: 90)
                TableColumn(L("下载"), value: \.downloadRate) { Text(Format.rate($0.downloadRate)).monospacedDigit() }
                    .width(76)
                TableColumn(L("上传"), value: \.uploadRate) { Text(Format.rate($0.uploadRate)).monospacedDigit() }
                    .width(76)
                TableColumn(L("已收"), value: \.totalReceived) { Text(Format.bytes($0.totalReceived)).monospacedDigit() }
                    .width(70)
                TableColumn(L("已发"), value: \.totalSent) { Text(Format.bytes($0.totalSent)).monospacedDigit() }
                    .width(70)
            }
        }
        .navigationTitle(L("连接"))
    }

    private var rows: [ConnectionInfo] {
        snapshot.activeConnections
            .filter { showsLoopback || !$0.record.isLoopback }
            .filter { protocolFilter == .all || $0.record.transport.rawValue == protocolFilter.rawValue }
            .filter { item in
                query.isEmpty
                    || item.appName.localizedCaseInsensitiveContains(query)
                    || item.remoteText.localizedCaseInsensitiveContains(query)
                    || item.localText.localizedCaseInsensitiveContains(query)
            }
            .sorted(using: sortOrder)
    }
}

/// 端口页：正在监听的 TCP 端口与绑定的 UDP 端口。
struct NetworkPortsPage: View {
    let snapshot: NetworkActivitySnapshot
    @State private var query = ""
    @State private var sortOrder = [KeyPathComparator(\ConnectionInfo.localPort)]
    @State private var pending: ProcessEntry?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField(L("搜索端口或应用"), text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                Spacer()
                Text(L("%@ 个监听", String(rows.count))).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(12)
            Table(rows, sortOrder: $sortOrder) {
                TableColumn(L("端口"), value: \.localPort) { Text(String($0.localPort)).monospacedDigit() }
                    .width(60)
                TableColumn(L("协议"), value: \.protocolText).width(50)
                TableColumn(L("监听地址"), value: \.localText) { item in
                    HStack(spacing: 5) {
                        Text(item.record.local.host == "*" ? L("所有接口") : item.record.local.host).lineLimit(1)
                        if item.record.local.scope == .loopback { ScopeBadge(scope: .loopback) }
                    }
                }
                .width(min: 140, ideal: 200)
                TableColumn(L("服务"), value: \.serviceText).width(min: 60, ideal: 80)
                TableColumn(L("应用"), value: \.appName) { item in
                    HStack(spacing: 6) {
                        ProcessIcon(path: item.app?.iconPath, appPid: item.app?.appPid, size: 16)
                        Text(item.appName).lineLimit(1)
                    }
                }
                .width(min: 160, ideal: 220)
                TableColumn("PID", value: \.pidValue) { Text(String($0.pidValue)).monospacedDigit() }.width(60)
                TableColumn(L("操作")) { item in
                    TerminateCell(process: item.process) { pending = $0 }
                }
                .width(76)
            }
        }
        .navigationTitle(L("端口"))
        .confirmationDialog(
            L("结束“%@”（PID %@）？", pending?.name ?? "", pending.map { String($0.pid) } ?? ""),
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible
        ) {
            Button(L("结束")) { terminate(.graceful) }
            Button(L("强制结束"), role: .destructive) { terminate(.force) }
            Button(L("取消"), role: .cancel) { pending = nil }
        } message: {
            Text(L("该进程正在监听端口，结束后相关服务会停止。强制结束不会给进程保存数据的机会。"))
        }
        .alert(
            L("无法结束进程"),
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button(L("好")) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    private func terminate(_ mode: ProcessTerminator.Mode) {
        guard let process = pending else { return }
        pending = nil
        failure = ProcessTerminator.terminate(process, mode: mode)?.message
    }

    private var rows: [ConnectionInfo] {
        snapshot.listeners
            .filter { item in
                query.isEmpty
                    || String(item.localPort).contains(query)
                    || item.appName.localizedCaseInsensitiveContains(query)
            }
            .sorted(using: sortOrder)
    }
}

/// 端口表的“操作”列：可结束时显示按钮，否则说明原因。
private struct TerminateCell: View {
    let process: ProcessEntry?
    let onRequest: (ProcessEntry) -> Void

    var body: some View {
        if let process, process.isCurrentUser, !ProcessTerminator.isProtected(pid: process.pid) {
            Button(L("结束…")) { onRequest(process) }
                .controlSize(.small)
        } else {
            HStack(spacing: 3) {
                GlyphImage(glyph: .lock, size: 11)
                Text(process == nil ? L("已退出") : L("需管理员")).font(.system(size: 10))
            }
            .foregroundStyle(.tertiary)
            .help(process == nil ? L("进程已退出") : L("属于其他用户或受保护的进程，需要管理员权限才能结束"))
        }
    }
}

extension ConnectionInfo {
    var protocolText: String { record.transport.rawValue + (record.isIPv6 ? "6" : "") }
    var serviceText: String {
        record.local.port.flatMap { PortService.name(port: $0, transport: record.transport) } ?? "—"
    }
    var pidValue: Int { Int(record.pid) }
}
