import SwiftUI
import UIKit

/// The tabs lay out and load their cached content underneath the system-color
/// backdrop. Nothing here waits for the network, blocks taps or runs on resume.
struct LaunchTransition: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = Stage.initial

    private var icon: HomeIcon {
        let name = UIApplication.shared.alternateIconName
        return HomeIcon.allCases.first { $0.alternateName == name } ?? .amber
    }

    private enum Stage { case initial, settled, revealing, finished }

    var body: some View {
        Group {
            if !reduceMotion && stage != .finished {
                ZStack {
                    Color(uiColor: .systemBackground)
                    ZStack {
                        // UIKit renders the default mark before SwiftUI has
                        // access to the user's alternate icon selection.
                        Image(HomeIcon.amber.launch)
                            .opacity(icon == .amber || stage == .initial ? 1 : 0)
                        if icon != .amber {
                            Image(icon.launch).opacity(stage == .initial ? 0 : 1)
                        }
                    }
                    .scaleEffect(stage == .initial ? 1 : stage == .settled ? 1.04 : 1.26)
                }
                .opacity(stage == .revealing ? 0 : 1)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.identity)
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            if reduceMotion || phase == .background { stage = .finished; return }
            guard phase == .active, stage == .initial else { return }
            withAnimation(.easeOut(duration: 0.14)) {
                stage = .settled
            } completion: {
                guard stage == .settled else { return }
                withAnimation(.timingCurve(0.36, 0.04, 0.26, 1, duration: 0.34)) {
                    stage = .revealing
                } completion: {
                    stage = .finished
                }
            }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { stage = .finished }
        }
    }
}
