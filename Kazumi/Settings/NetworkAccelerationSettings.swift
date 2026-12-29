import KazumiCore
import SwiftUI

/// The default remains usable without setup. Present the recipients once
/// before public artwork can leave its original host.
struct PublicNetworkNotice: View {
    @Environment(AppModel.self) private var app
    @AppStorage(ArtworkNetworkPreferences.noticeKey) private var shown = false
    @State private var visible = false
    private var artwork = ArtworkNetworkPreferences()

    var body: some View {
        if !shown || visible {
            VStack(alignment: .leading, spacing: 6) {
                Text("公开内容加速").font(.headline)
                Text("公开图片可由 wsrv.nl 加载。默认规则可由 GitHub Raw、GitCode、jsDelivr、gh-proxy 或 ghfast 提供。可在“网络与缓存”分别调整。")
                    .font(.footnote).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("图片与默认规则仅用原站") {
                        artwork.selection = .original
                        app.network.selectRuleMode(.raw)
                        let options = artwork.options
                        Task { await ArtworkCache.shared.selectionChanged(to: options) }
                        visible = false
                    }
                    Spacer(minLength: 8)
                    Button("知道了") { visible = false }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("networkNoticeDismiss")
                }
            }
            .padding(.horizontal).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial)
            .onAppear {
                visible = true
                shown = true
            }
        }
    }
}

/// Use the same selection in Settings, the catalog and the Mac quick install.
struct RuleSourceMenu: View {
    @Environment(AppModel.self) private var app
    var compact = false

    var body: some View {
        Picker(selection: Binding(get: { app.network.ruleMode }, set: app.network.selectRuleMode)) {
            ForEach(RuleSourceMode.allCases, id: \.self) { mode in
                Text(mode.label).tag(mode)
            }
        } label: {
            if compact {
                Text("规则仓库加速")
            } else {
                AccelerationLabel("规则仓库加速", "默认仓库的规则下载与更新")
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("ruleLoadingMode")
    }
}

private struct AccelerationLabel: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 2)
    }
}

struct NetworkAccelerationSettings: View {
    @Environment(AppModel.self) private var app
    @AppStorage("ruleRepository") private var repository = ""
    private var artwork = ArtworkNetworkPreferences()

    private var custom: Bool {
        !repository.trimmed.isEmpty && repository.trimmed != RuleRepository.official
    }

    var body: some View {
        Section {
            NavigationLink {
                CatalogSourceSettings(sources: app.network.catalogSources)
            } label: {
                LabeledContent {
                    Text(app.network.catalogSources.mode.label)
                } label: {
                    AccelerationLabel("番剧条目加速", "时间表、热门、详情与分集")
                }
            }
            .accessibilityIdentifier("catalogLoadingMode")
            RuleSourceMenu().disabled(custom)
            Picker(selection: Binding(get: { artwork.selection }, set: { artwork.selection = $0 })) {
                Text("自动（推荐）").tag(ArtworkPreference.automatic)
                Text("仅原图").tag(ArtworkPreference.original)
                Text("优先加速（wsrv.nl）").tag(ArtworkPreference.relay)
            } label: {
                AccelerationLabel("图片加速", "Bangumi 公开封面与头像")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("imageLoadingMode")
        } header: {
            Text("内容加速")
        } footer: {
            VStack(alignment: .leading, spacing: 5) {
                Text("自动选择近期可用的来源。使用指定代理或观测到系统代理时优先原站。选择原站仍遵循代理设置。")
                if custom {
                    Text("当前使用自定义规则仓库，只访问你指定的仓库。")
                } else if app.network.ruleMode == .automatic {
                    Text("默认规则可由 GitHub Raw、GitCode、jsDelivr、gh-proxy 或 ghfast 提供。")
                }
                if artwork.selection != .original {
                    Text("wsrv.nl 可接收公开图片地址，并将连接 IP 和访问时间保留 7 天。选择“仅原图”即可关闭。")
                }
            }
        }
        .onChange(of: artwork.options) { _, options in
            Task { await ArtworkCache.shared.selectionChanged(to: options) }
        }
    }
}

private struct CatalogSourceSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var mode: PublicCatalogSources.Mode
    @State private var address: String
    @State private var error: String?

    init(sources: PublicCatalogSources) {
        _mode = State(initialValue: sources.mode)
        _address = State(initialValue: sources.mirror?.absoluteString ?? "")
    }

    var body: some View {
        Form {
            Section {
                Picker("番剧条目加速", selection: $mode) {
                    ForEach(PublicCatalogSources.Mode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                .accessibilityIdentifier("catalogSourceChoice")
            } footer: {
                Text("默认使用 Bangumi 官方接口。填写镜像后，自动模式会参考近期请求结果。优先镜像不可用时可尝试原站。")
            }
            Section {
                TextField("https://example.org/bangumi/", text: $address)
                    .inputKeyboard(.ascii).preserveCase().autocorrectionDisabled()
                    .accessibilityLabel("公开 HTTPS 镜像地址")
                    .accessibilityIdentifier("catalogMirrorAddress")
                if !address.isEmpty {
                    Button("移除镜像", role: .destructive) {
                        address = ""
                        if mode == .preferMirror { mode = .automatic }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            } header: {
                Text("公开 HTTPS 镜像（选填）")
            } footer: {
                Text("仅填写你信任的兼容服务，可带路径前缀。公开请求可能包含条目编号与页码。搜索词、账号、Cookie 和个人媒体不会发送给镜像。地址仅保存在本机。")
            }
            Button("保存") {
                do {
                    let sources = try PublicCatalogSources(mode: mode, address: address)
                    app.network.selectCatalogSources(sources)
                    dismiss()
                } catch {
                    self.error = readableError(error)
                }
            }
            .disabled(mode == .preferMirror && address.trimmed.isEmpty)
            .accessibilityIdentifier("saveCatalogSource")
        }
        .navigationTitle("番剧条目加速")
        .inlineTitle()
        .onChange(of: address) { _, _ in error = nil }
        .onChange(of: mode) { _, _ in error = nil }
    }
}
