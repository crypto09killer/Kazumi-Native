import KazumiCore
import SwiftUI

/// One user action owns the whole batch. Once all files have been validated the atomic library
/// save is allowed to finish. Cancelling before that point rolls the whole batch back.
@MainActor @Observable
final class MovieImport {
    static let matroskaNote = "MKV 将生成 MP4 播放副本。会先检查设备和轨道，遇到无法保留的副轨会请你确认。文字字幕保留对白和时间。"
    private(set) var question: MatroskaInspection?
    @ObservationIgnored private var decision: CheckedContinuation<Set<Int>, Error>?
    private(set) var count = 0
    private(set) var completed = 0
    private(set) var fraction = 0.0
    private(set) var kinds: [String] = []
    var preparingMatroska: Bool { kinds.indices.contains(completed) && kinds[completed] == "mkv" }
    private(set) var cancelling = false
    private(set) var running = false
    var issue: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    func start(
        _ files: [URL], in app: AppModel, show: Show, first: Int, replacing: [Int: SavedFile] = [:],
        folder: FolderSelection? = nil,
        onSaved: @escaping @MainActor () -> Void = {}
    ) {
        guard !running, !files.isEmpty else { return }
        running = true
        cancelling = false
        count = files.count
        kinds = files.sorted(by: MovieFolder.before).map { $0.pathExtension.lowercased() }
        completed = 0
        fraction = 0
        issue = nil
        task = Task {
            defer {
                running = false
                cancelling = false
                task = nil
            }
            do {
                try await app.importFiles(
                    files, to: show, from: first, replacing: replacing, folder: folder,
                    confirmTracks: .init(choose: { try await self.confirm($0) }),
                    progress: {
                        self.completed = $0; self.fraction = 0
                    },
                    preparing: { self.fraction = max(self.fraction, $0) })
                if !Task.isCancelled { onSaved() }
            } catch {
                if !Task.isCancelled { issue = readableError(error) }
            }
        }
    }

    private func confirm(_ report: MatroskaInspection) async throws -> Set<Int> {
        try Task.checkCancellation()
        guard running, !cancelling, decision == nil else { throw CancellationError() }
        return try await withCheckedThrowingContinuation { continuation in
            decision = continuation
            question = report
        }
    }

    func acceptSkippedTracks() {
        guard !cancelling, let question, let decision else { return }
        self.decision = nil
        self.question = nil
        decision.resume(returning: question.proposedSkips)
    }

    func cancel() {
        guard running, completed < count, !cancelling else { return }
        cancelling = true
        task?.cancel()
        let pending = decision
        decision = nil
        question = nil
        pending?.resume(throwing: CancellationError())
    }
}

extension View {
    func movieImportProgress(_ process: MovieImport) -> some View {
        modifier(MovieImportProgress(process: process))
    }
}

private struct MovieImportProgress: ViewModifier {
    @Bindable var process: MovieImport
    func body(content: Content) -> some View {
        content
            .disabled(process.running)
            .interactiveDismissDisabled(process.running)
            .accessibilityHidden(process.running)
            .overlay {
                if let report = process.question {
                    MovieTrackReview(process: process, report: report)
                } else if process.running {
                    VStack(spacing: 16) {
                        if process.cancelling {
                            ProgressView("正在取消导入")
                        } else if process.completed == process.count {
                            ProgressView("正在保存到媒体库")
                        } else {
                            if process.count > 1 || process.fraction > 0 {
                                ProgressView(
                                    value: Double(process.completed) + process.fraction,
                                    total: Double(process.count)
                                ) {
                                    if process.count > 1 {
                                        Text("正在导入 \(process.completed + 1) / \(process.count)")
                                    } else {
                                        Text("正在准备 MKV 播放副本")
                                    }
                                } currentValueLabel: {
                                    if process.preparingMatroska {
                                        HStack {
                                            if process.count > 1 { Text("准备 MKV 播放副本") }
                                            Spacer()
                                            Text(process.fraction, format: .percent.precision(.fractionLength(0)))
                                                .monospacedDigit()
                                        }.foregroundStyle(.secondary)
                                    }
                                }.frame(maxWidth: 222)
                            } else {
                                ProgressView(process.preparingMatroska ? "正在准备 MKV 播放副本" : "正在导入视频")
                            }
                            Button("取消导入", role: .cancel, action: process.cancel)
                                .accessibilityIdentifier("cancelMovieImport")
                        }
                    }.padding(24).glassEffect(.regular, in: .rect(cornerRadius: 24))
                }
            }
            .onDisappear { process.cancel() }
            .statusMessage($process.issue)
    }
}

private struct MovieTrackReview: View {
    let process: MovieImport
    let report: MatroskaInspection

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("确认跳过不兼容的副轨").font(.headline).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: report.fileName).font(.subheadline.weight(.medium))
                    Text("以下选择只影响这份播放副本，原文件保持不变。")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Label("保留的轨道", systemImage: "checkmark.circle").font(.subheadline.bold())
                    ForEach(report.kept) { item in
                        Text(verbatim: item.summary).font(.callout)
                    }
                    Divider()
                    Label("需要跳过的轨道", systemImage: "exclamationmark.triangle")
                        .font(.subheadline.bold()).foregroundStyle(.orange)
                    ForEach(report.incompatible) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: item.summary).font(.callout)
                            Text(item.issue?.errorDescription ?? "无法保留此轨道。")
                                .foregroundStyle(.secondary).font(.footnote)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Button(action: process.acceptSkippedTracks) {
                Text("跳过所列副轨并继续").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("confirmMovieTrackSkip")
            Button(role: .cancel, action: process.cancel) {
                Text(process.count > 1 ? "取消整批导入" : "取消导入").frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("cancelMovieImport")
        }
        .padding(20)
        .frame(maxWidth: 510, maxHeight: 580)
        .background(.regularMaterial, in: .rect(cornerRadius: 22))
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.16))
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("movieTrackReview")
    }
}
