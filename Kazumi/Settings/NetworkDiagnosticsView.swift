import KazumiCore
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct NetworkDiagnosticsView: View {
    private enum Check: String, CaseIterable {
        case calendar = "测试公开时间表"
        case original = "测试原图"
        case accelerated = "测试图片加速"
        case rules = "检查规则索引和文件"
        case playback = "查看最近一次播放阶段"

        var symbol: String {
            switch self {
            case .calendar: "calendar"
            case .original: "photo"
            case .accelerated: "bolt"
            case .rules: "doc.text.magnifyingglass"
            case .playback: "play.rectangle"
            }
        }
    }
    private struct Job: Identifiable {
        let id = UUID()
        let check: Check
        let epoch = CatalogRouting.shared.snapshot.epoch
    }
    @Environment(AppModel.self) private var app
    @AppStorage("ruleRepository") private var repository = ""
    private var ruleMode: RuleSourceMode { app.network.ruleMode }
    private var artwork = ArtworkNetworkPreferences()
    @State private var job: Job?
    @State private var results: [Check: [NetworkDiagnostic]] = [:]
    @State private var message: String?
    @State private var report: NetworkDiagnosticReport?
    @State private var confirmClear = false

    private var accelerated: Bool { artwork.options.permitted && artwork.options.preference != .original }
    private var official: Bool { repository.trimmed.isEmpty || repository.trimmed == RuleRepository.official }
    private var allRows: [NetworkDiagnostic] { Check.allCases.flatMap { results[$0] ?? [] } }

    var body: some View {
        Form {
            Section {
                LabeledContent("当前设置", value: app.network.label)
                if let job {
                    HStack {
                        ProgressView()
                        Text(job.check.rawValue)
                        Spacer()
                        Button("取消") { self.job = nil }
                    }
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } footer: {
                Text("按需单独检查，使用已保存的连接方式。无法观测的出口显示为未知。实网耗时来自请求指标，用时还包括排队和校验。")
            }

            Section {
                if !app.network.catalogEnabled {
                    Text("已关闭在线番剧资料与海报。").font(.footnote).foregroundStyle(.secondary)
                }
                Group {
                    check(.calendar)
                    check(.original)
                    check(.accelerated)
                }.disabled(!app.network.catalogEnabled)
            } header: {
                Text("资料与图片")
            } footer: {
                Text(
                    accelerated
                        ? "两次图片检查分别请求同一张固定公开封面。测试加速时会把公开图片地址交给 wsrv.nl。"
                        : "原图检查使用固定的公开封面。未授权加速或已选择仅原图，不会向加速服务发送请求。")
            }
            Section {
                check(.rules)
            } header: {
                Text(official ? "默认规则仓库" : "自定义规则仓库")
            } footer: {
                Text(
                    "读取当前仓库的索引，校验首条规则的文件。不会安装、执行规则或更新快照。"
                        + (official ? "当前选择为“" + ruleMode.label + "”。" : "只请求自定义仓库。"))
            }
            Section {
                check(.playback)
            } header: {
                Text("播放")
            } footer: {
                Text("只查看本次运行中最近一次打开的阶段，不重新访问站点。系统播放器内部请求可能无法观测，声音需要实际收听。")
            }
            Section {
                Button("预览脱敏报告", systemImage: "doc.text") { preview() }
                    .disabled(job != nil || allRows.isEmpty)
                    .accessibilityIdentifier("previewNetworkReport")
                Button("清除线路记录", systemImage: "arrow.counterclockwise") { confirmClear = true }
                    .accessibilityIdentifier("clearEndpointHistory")
            } footer: {
                Text("仅保留本页检查结果。报告不含网址、代理地址、搜索词、账号、个人 IP 或播放标识。")
            }
        }
        .navigationTitle("网络诊断")
        .inlineTitle()
        .task(id: job?.id) { if let job { await run(job) } }
        .onDisappear { job = nil }
        .onChange(of: app.discovery.epoch) { _, _ in invalidate() }
        .onChange(of: artwork.options) { _, _ in invalidate() }
        .onChange(of: ruleMode) { _, _ in invalidate() }
        .onChange(of: repository) { _, _ in invalidate() }
        .sheet(item: $report) { NetworkReportPreview(report: $0) }
        .confirmationDialog("清除本次线路记录？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除线路记录", role: .destructive) {
                invalidate()
                app.network.clearHistory()
                message = "已清除线路记录。"
            }
        } message: {
            Text("将重置近期成功和失败记录，清除诊断结果。正在使用的本机回环会重建。不会删除代理设置、内容缓存、观看记录或下载。服务限流仍然有效。")
        }
    }

    @ViewBuilder
    private func check(_ kind: Check) -> some View {
        Button(kind.rawValue, systemImage: kind.symbol) {
            results[kind] = nil
            message = nil
            job = Job(check: kind)
        }
        .disabled(job != nil || (kind == .accelerated && !accelerated))
        .accessibilityIdentifier("diagnostic-" + kind.symbol)
        if let rows = results[kind] {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 5) {
                    Text(row.step.label + " · " + row.result.label)
                        .font(.subheadline.weight(.medium))
                    Text(row.detail).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    if case .failed(let kind) = row.result {
                        Text(
                            NetworkFailure(kind, status: row.status, proxy: row.mode == .proxy).localizedDescription
                        )
                        .font(.footnote).foregroundStyle(.red)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func run(_ active: Job) async {
        let checks = PublicNetworkProbes()
        let rows: [NetworkDiagnostic]
        do {
            guard active.epoch == CatalogRouting.shared.snapshot.epoch else { throw CancellationError() }
            switch active.check {
            case .calendar:
                var items = app.discovery.items
                items.discardExpired()
                let state: NetworkDiagnostic.Result =
                    !items.hasContent(.calendar) ? .absent : items.fresh(.calendar) ? .cached : .stale
                // A mirror-enabled snapshot may contain data from either source.
                let target: NetworkDiagnostic.Target =
                    state != .absent && items.cacheNamespace == nil ? .catalog : .unknown
                let cache = NetworkDiagnostic(.calendar, target: target, mode: .local, result: state)
                rows = [cache, try await checks.calendar()]
            case .original, .accelerated:
                rows = try await checks.artwork(
                    accelerated: active.check == .accelerated, allowAcceleration: accelerated,
                    cache: HTTPClient.shared.cache
                ) { ArtworkCache.decode($0, 128) != nil }
            case .rules:
                rows = try await checks.rules(repository, mode: ruleMode, store: LocalFiles.ruleIndex)
            case .playback:
                rows = app.network.playback?.summary ?? []
            }
            try Task.checkCancellation()
            guard active.epoch == CatalogRouting.shared.snapshot.epoch, job?.id == active.id
            else { throw CancellationError() }
            if rows.isEmpty {
                message = "暂无播放记录。请先打开一集视频。"
            } else {
                results[active.check] = rows
            }
        } catch {
            guard job?.id == active.id else { return }
            if !Task.isCancelled {
                message =
                    error is CancellationError
                    ? "网络已变化，请重新检查。" : NetworkFailure.classify(error).localizedDescription
            }
        }
        if job?.id == active.id { job = nil }
    }

    private func invalidate() {
        job = nil
        report = nil
        if !results.isEmpty { message = "连接或权限已变化，请重新检查。" }
        results.removeAll()
    }

    private func preview() {
        #if os(macOS)
        let platform: NetworkDiagnosticReport.Platform = .macOS
        #else
        let platform: NetworkDiagnosticReport.Platform =
            UIDevice.current.userInterfaceIdiom == .pad ? .iPadOS : .iOS
        #endif
        let bundle = Bundle.main
        report = NetworkDiagnosticReport(
            allRows, platform: platform,
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    }
}

private struct NetworkReportPreview: View {
    let report: NetworkDiagnosticReport
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: report.text)
                    .font(.footnote.monospacedDigit()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("脱敏报告")
            .inlineTitle()
            .toolbar { CloseButton() }
            .safeAreaInset(edge: .bottom) {
                Button(copied ? "已复制" : "复制脱敏报告", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    #if os(macOS)
                    let board = NSPasteboard.general
                    board.clearContents()
                    copied = board.setString(report.text, forType: .string)
                    #else
                    UIPasteboard.general.setItems(
                        [[UTType.utf8PlainText.identifier: report.text]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                    copied = true
                    #endif
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("copyNetworkReport")
                .padding()
            }
        }
        #if os(macOS)
        .macSheet()
        #endif
    }
}
