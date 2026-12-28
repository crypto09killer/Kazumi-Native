import SwiftUI
import UIKit

/// The tabs lay out underneath the mark. Do not wait for a network request,
/// consume gestures, or replay the launch sequence when returning to the app.
struct LaunchTransition: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finished = false

    private var icon: HomeIcon {
        let name = UIApplication.shared.alternateIconName
        return HomeIcon.allCases.first { $0.alternateName == name } ?? .amber
    }

    var body: some View {
        Group {
            if !reduceMotion && !finished {
                KazumiLaunchMark(icon: icon, active: phase == .active, finished: $finished)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.identity)
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            if reduceMotion || phase == .background { finished = true }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { finished = true }
        }
    }
}
