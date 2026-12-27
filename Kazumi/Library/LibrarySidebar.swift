import KazumiCore
import SwiftUI

/// Native sidebar additions only appear in the expanded iPad tab presentation.
struct LibrarySidebar: View {
    // iPadOS can host sidebar accessories outside the WindowGroup's injected environment.
    let app: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("快速访问").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.bottom, 6)
            item("观看历史", icon: "clock.arrow.circlepath", destination: .history, id: "sidebarHistory")
            item("本地媒体", icon: "arrow.down.circle", destination: .storage, id: "sidebarStorage")
            if !app.library.groups.isEmpty {
                Text("我的片单").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.top, 18).padding(.bottom, 6)
                ForEach(app.library.groups.prefix(6), id: \.self) { group in
                    item(group, icon: "folder", destination: .group(group), id: "sidebarGroup-" + group)
                }
                if app.library.groups.count > 6 {
                    Button("所有片单") { app.openLibrary() }.frame(minHeight: 44)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 18).padding(.horizontal, 10)
    }

    private func item(_ title: String, icon: String, destination: Destination, id: String) -> some View {
        Button {
            app.openLibrary(destination)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(.tint).frame(width: 24)
                Text(title).lineLimit(1).foregroundStyle(.primary)
                Spacer(minLength: 0)
                if destination == .storage, !app.downloads.jobs.isEmpty {
                    Text(String(app.downloads.jobs.count)).font(.caption.monospacedDigit()).foregroundStyle(
                        .secondary)
                }
            }
            .font(.body).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct SidebarContinuation: View {
    let app: AppModel
    var body: some View {
        if let entry = app.library.continuing.first {
            Button {
                app.play(entry.show)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill").foregroundStyle(.tint).frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.show.title).lineLimit(1).font(.subheadline.weight(.medium))
                        Text("继续第 \(entry.nextEpisode) 集").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 12).frame(minHeight: 56)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("sidebarResume")
        }
    }
}
