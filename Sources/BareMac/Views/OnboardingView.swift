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
        .background(BackdropGradient(tint: .pink))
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
            HealthOrb(score: 92, scanning: false).frame(width: 180, height: 180)
            Text("Meet BareMac")
                .font(.system(size: 40, weight: .semibold, design: .rounded))
            Text("Your Mac's storage, memory, protection and upkeep in one calm place. Every number is measured, every path is shown, and everything it moves can be put back.")
                .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 460)
        }
        .padding(30)
    }

    private var promises: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Seven promises").font(.system(size: 30, weight: .semibold, design: .rounded))
            promise("arrow.uturn.backward", "Trash first", "Everything BareMac moves goes to the Trash, logged, with Put Back.")
            promise("wifi.slash", "Offline", "No analytics, no accounts, no update checks unless you turn them on.")
            promise("lock.open", "No hidden helpers", "Tasks that need your password ask macOS for it each time. Nothing stays installed.")
            promise("ruler", "Measured, never guessed", "Every size comes from the files themselves.")
            promise("eye", "Preview first", "Nothing moves until you see the exact list and confirm.")
            promise("checklist", "Known places only", "BareMac only touches folders it knows are safe.")
            promise("hand.raised", "Honest", "No RAM-booster theater. If it can't be done truthfully, it isn't here.")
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
                .font(.system(size: 30, weight: .semibold, design: .rounded))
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
            HealthOrb(score: 92, scanning: true).frame(width: 150, height: 150)
            Text("Ready for your first check-up").font(.system(size: 30, weight: .semibold, design: .rounded))
            Text("It takes about a minute. BareMac measures caches, build data, leftovers and the Trash, checks background items, and reads memory. Nothing moves until you review the list.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 480)
            Text("BareMac also lives in your menu bar, with live numbers when you click it.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(30)
    }
}

/// A slow, deep gradient behind a screen, tinted per module.
struct BackdropGradient: View {
    var tint: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            (colorScheme == .dark ? Color.black : Color.white)
            RadialGradient(colors: [tint.opacity(colorScheme == .dark ? 0.35 : 0.18), .clear], center: .topTrailing, startRadius: 20, endRadius: 520)
            RadialGradient(colors: [Color.blue.opacity(colorScheme == .dark ? 0.30 : 0.14), .clear], center: .bottomLeading, startRadius: 20, endRadius: 560)
        }
        .ignoresSafeArea()
    }
}
