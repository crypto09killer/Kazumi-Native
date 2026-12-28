import Observation
import SwiftUI
import UIKit

enum HomeIcon: String, CaseIterable, Identifiable {
    case amber = "Amber"
    case ocean = "Ocean"
    case teal = "Teal"
    case indigo = "Indigo"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .amber: "暖霞琥珀"
        case .ocean: "经典晴蓝"
        case .teal: "深邃海青"
        case .indigo: "暮色钴靛"
        }
    }

    // UIKit represents the primary icon with nil. The alternate asset names
    // must match the ones supplied to actool in both build configurations.
    var alternateName: String? { self == .amber ? nil : "Kazumi" + rawValue }
    var assetName: String { alternateName ?? "Kazumi" }
    var daylight: String { "Preview" + rawValue + "Default" }
    var night: String { "Preview" + rawValue + "Dark" }
    var launch: String { "Launch" + rawValue }
}

@MainActor protocol HomeIconService: AnyObject {
    var supportsAlternateIcons: Bool { get }
    var alternateIconName: String? { get }
    func setAlternateIconName(_ name: String?) async throws
}

extension UIApplication: HomeIconService {}

@MainActor @Observable final class HomeIconSelection {
    private let service: any HomeIconService
    private(set) var current: HomeIcon?
    private(set) var pending: HomeIcon?
    private(set) var supported = false
    var notice: String?

    init(service: any HomeIconService = UIApplication.shared) {
        self.service = service
        refresh()
    }

    // Read the actual selection on launch and foregrounding. Keeping a
    // separate preference can diverge from the Home Screen after a failure.
    func refresh() {
        supported = service.supportsAlternateIcons
        let name = service.alternateIconName
        current = HomeIcon.allCases.first { $0.alternateName == name }
    }

    func select(_ icon: HomeIcon) async {
        guard pending == nil else { return }
        refresh()
        notice = nil
        guard icon != current else { return }
        guard supported else {
            notice = "系统暂不允许更改主屏幕图标。"
            return
        }
        pending = icon
        defer { pending = nil }
        do {
            try await service.setAlternateIconName(icon.alternateName)
            refresh()
            if current != icon { notice = "系统还没有应用所选图标，请稍后再试。" }
        } catch {
            refresh()
            notice = "未能更改应用图标。请返回主屏幕确认，或稍后再试。"
        }
    }
}

struct HomeIconLink: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var selection = HomeIconSelection()

    var body: some View {
        NavigationLink {
            HomeIconPicker(selection: selection)
        } label: {
            LabeledContent {
                Text(selection.current?.title ?? "当前图标")
            } label: {
                Label {
                    Text("应用图标")
                } icon: {
                    if let icon = selection.current {
                        Image(scheme == .dark ? icon.night : icon.daylight)
                            .resizable().frame(width: 29, height: 29)
                    } else {
                        Image(systemName: "app.dashed")
                    }
                }
            }
        }
        .accessibilityIdentifier("settingsIcons")
        .onAppear { selection.refresh() }
        .onChange(of: phase) { _, phase in
            if phase == .active { selection.refresh() }
        }
    }
}

private struct HomeIconPicker: View {
    @Bindable var selection: HomeIconSelection
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Form {
            Section {
                ForEach(HomeIcon.allCases) { icon in
                    let active = selection.current == icon
                    Button {
                        Task { await selection.select(icon) }
                    } label: {
                        HStack(spacing: 16) {
                            previews(icon)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(icon.title).fontWeight(.medium)
                                if icon == .amber {
                                    Text("默认图标").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            if selection.pending == icon {
                                ProgressView()
                            } else if active {
                                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.tint)
                            }
                        }
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!selection.supported || selection.pending != nil)
                    .accessibilityLabel(icon.title + (icon == .amber ? "，默认图标" : ""))
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("homeIcon-" + icon.rawValue)
                }
            } footer: {
                if selection.supported {
                    Text("每行依次展示默认和深色外观。主屏幕的着色和透明效果由系统控制。")
                } else {
                    Text("系统暂不允许更改主屏幕图标。")
                }
            }
        }
        .navigationTitle("应用图标")
        .navigationBarTitleDisplayMode(.inline)
        .statusMessage($selection.notice)
        .onAppear { selection.refresh() }
        .onChange(of: phase) { _, value in
            if value == .active { selection.refresh() }
        }
    }

    private func previews(_ icon: HomeIcon) -> some View {
        HStack(spacing: 8) {
            Image(icon.daylight).resizable().aspectRatio(1, contentMode: .fit)
            Image(icon.night).resizable().aspectRatio(1, contentMode: .fit)
        }
        .frame(minWidth: 80, idealWidth: 128, maxWidth: 128, minHeight: 36, maxHeight: 60)
        .accessibilityHidden(true)
    }
}
