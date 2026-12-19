import BareMacCore
import SwiftUI

/// First launch: four calm pages. Welcome, the promises, Full Disk Access (it notices
/// the moment you allow it), then the first Check-up. No account, no paywall.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(OnboardingView.key) private var hasOnboarded = false
    @State private var page = 0

    static let key = "hasOnboarded"

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch page {
                case 0: welcome
                case 1: promises
                case 2: access
                default: ready
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            .id(page)

            HStack {
                HStack(spacing: 7) {
                    ForEach(0..<4) { index in
                        Capsule()
                            .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: index == page ? 18 : 7, height: 7)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Page \(page + 1) of 4")
                Spacer()
                if page > 0, page < 3 {
                    Button("Back") { go(page - 1) }
                }
                Button(page == 3 ? "Run My First Check-up" : "Continue") {
                    if page == 3 { finish() } else { go(page + 1) }
                }
                .prominentButton()
                .keyboardShortcut(.defaultAction)
            }
            .padding(22)
            .glass(.rounded(0))
        }
        .frame(width: 640, height: 520)
        .interactiveDismissDisabled()
    }

    private func go(_ next: Int) {
        if reduceMotion { page = next } else { withAnimation(.smooth(duration: 0.45)) { page = next } }
    }

    private func finish() {
        hasOnboarded = true
        model.selection = .checkup
        model.scan(.checkup)
        dismiss()
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text("Meet BareMac")
                .font(.system(size: 40, weight: .semibold))
            Text("Your Mac's storage, memory, protection and upkeep in one calm place. Every number is measured, every path is shown, and everything it moves can be put back.")
                .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 460)
        }
        .padding(30)
    }

    private var promises: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How BareMac works").font(.system(size: 30, weight: .semibold))
            promise("arrow.uturn.backward", "Trash first", "Cleanup moves things to the Trash, logged, with Put Back. Removing for good only happens in Advanced mode, when you ask.")
            promise("wifi.slash", "Offline", "No analytics, no accounts, no update checks. The network check runs only when you ask.")
            promise("lock.open", "No hidden helpers", "Tasks that need your password ask macOS for it each time. Nothing stays installed.")
            promise("ruler", "Measured, never guessed", "Every size comes from the files themselves.")
            promise("eye", "Preview first", "Nothing moves until you see the exact list and confirm.")
            promise("checklist", "Known places only", "BareMac only touches folders it knows are safe.")
            promise("hand.raised", "Honest", "No fake RAM boosters. Where macOS already does the job well, BareMac says so.")
        }
        .padding(36)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func promise(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var access: some View {
        VStack(spacing: 20) {
            Image(systemName: model.hasFullDiskAccess ? "checkmark.shield.fill" : "externaldrive.badge.questionmark")
                .font(.system(size: 64))
                .foregroundStyle(model.hasFullDiskAccess ? .green : .orange)
                .contentTransition(.symbolEffect(.replace))
            Text(model.hasFullDiskAccess ? "Full Disk Access is on" : "Let BareMac see everything")
                .font(.system(size: 30, weight: .semibold))
            Text("With Full Disk Access, BareMac can measure your Trash, Mail downloads, device backups, App Store app caches and app permissions. It reads names and sizes, and nothing leaves your Mac. You can skip this and allow it later.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 480)
            if !model.hasFullDiskAccess {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Click Open Settings.")
                    Text("2. Turn on BareMac in the list (use + if it isn't there).")
                    Text("3. Come back here. BareMac notices on its own.")
                }
                .font(.callout)
                Button("Open Settings") { Workspace.openFullDiskAccessSettings() }
            }
        }
        .padding(30)
    }

    private var ready: some View {
        VStack(spacing: 20) {
            Image(systemName: "stethoscope").font(.system(size: 56, weight: .light)).foregroundStyle(.tint)
            Text("Ready when you are").font(.system(size: 30, weight: .semibold))
            Text("The first check-up takes about a minute. It only measures. Nothing moves until you review the list and say so.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 480)
            Text("BareMac also lives in your menu bar, with live numbers when you click it.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(30)
    }
}
