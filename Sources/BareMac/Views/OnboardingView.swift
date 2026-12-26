import BareMacCore
import SwiftUI

/// First launch: hello, then Full Disk Access (it notices the moment you allow it).
/// No account, no paywall.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(OnboardingView.key) private var hasOnboarded = false
    @State private var page = 0

    static let key = "hasOnboarded"

    var body: some View {
        VStack(spacing: 0) {
            SectionObject(destination: page == 0 ? .checkup : .protection)
                .frame(width: 440, height: 440).scaleEffect(0.62).frame(width: 280, height: 270)
                .id(page)
                .transition(.opacity)
            Text(page == 0 ? "Meet BareMac" : (model.hasFullDiskAccess ? "You're all set." : "One permission"))
                .font(.system(size: 36, weight: .light))
            Text(page == 0 ? "It finds what slows your Mac down. Nothing moves until you say so, and your files never leave this Mac."
                 : (model.hasFullDiskAccess ? "BareMac can see everything it needs to." : "Turn on BareMac under Full Disk Access, so it can measure your Trash and app caches. It reads names and sizes only."))
                .font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 400).frame(height: 62, alignment: .top).padding(.top, 10)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                if page == 0 {
                    Button("Continue") { withAnimation(reduceMotion ? nil : .smooth) { page = 1 } }.goldButton().keyboardShortcut(.defaultAction)
                } else if model.hasFullDiskAccess {
                    Button("Start") { finish() }.goldButton().keyboardShortcut(.defaultAction)
                } else {
                    Button("Not Now") { finish() }.clearButton()
                    Button("Open Settings") { Workspace.openFullDiskAccessSettings() }.goldButton().keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(34)
        .frame(width: 560, height: 520)
        .interactiveDismissDisabled()
    }

    private func finish() {
        hasOnboarded = true
        model.open(.checkup)
        dismiss()
    }
}
