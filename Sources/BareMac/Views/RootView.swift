import AppKit
import BareMacCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(OnboardingView.key) private var hasOnboarded = false

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 230, ideal: 250, max: 300)
        } detail: {
            DestinationView(destination: model.selection.destination)
        }
        .sheet(isPresented: sheetBinding) {
            ConfirmSheet().environment(model)
        }
        .sheet(isPresented: Binding(get: { !hasOnboarded }, set: { _ in })) {
            OnboardingView().environment(model)
        }
        .alert("BareMac couldn't do that", isPresented: errorBinding) {
            Button("OK") { model.clean.errorMessage = nil }
        } message: {
            Text(model.clean.errorMessage ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.didBecomeActive()
        }
        .onReceive(NotificationCenter.default.publisher(for: TrashWatcher.openLeftovers)) { _ in
            model.selection = .leftovers
        }
    }

    private var sheetBinding: Binding<Bool> {
        Binding(
            get: { model.clean.isPresentingSheet },
            set: { isPresented in
                if !isPresented, model.clean.stage == .confirming { model.clean.cancel(engine: model.engine) }
            }
        )
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.clean.errorMessage != nil }, set: { if !$0 { model.clean.errorMessage = nil } })
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(selection: selection) {
            ForEach(Destination.allCases) { destination in
                SidebarRow(destination: destination, value: value(for: destination), busy: isBusy(destination))
                    .tag(destination)
            }
        }
        .listStyle(.sidebar)
        .environment(\.defaultMinListRowHeight, 46)
        .safeAreaInset(edge: .bottom) {
            SafetyFooter()
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
        }
    }

    private var selection: Binding<Destination?> {
        Binding(get: { model.selection.destination }, set: { if let destination = $0 { model.open(destination) } })
    }

    private func isBusy(_ destination: Destination) -> Bool {
        destination.modules.contains { model.isScanning($0) }
    }

    /// One short number per place, measured: what's worth acting on there.
    private func value(for destination: Destination) -> String? {
        switch destination {
        case .cleanup:
            let bytes = model.suggestedBytes
            return bytes > 0 ? Format.bytes(bytes) : nil
        case .protection:
            let count = model.protection.audit.value?.findings.filter { $0.level == .suspicious }.count ?? 0
            return count > 0 ? "\(count)" : nil
        case .speed:
            return model.monitor.memory.map { Format.percent($0.usedFraction) }
        case .files:
            return model.disk.map { Format.bytes($0.availableForImportantUsageBytes) + " free" }
        default:
            return nil
        }
    }
}

/// A sidebar row: a filled icon tile, the name, and one measured number.
struct SidebarRow: View {
    let destination: Destination
    let value: String?
    let busy: Bool

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: destination.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(destination.tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(destination.title)
                .font(.system(size: 14, weight: .medium))
            Spacer(minLength: 4)
            if busy {
                ProgressView().controlSize(.mini)
            } else if let value {
                Text(value)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([destination.title, value].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The promise, always in view, in one quiet line.
struct SafetyFooter: View {
    var body: some View {
        Label("Trash first, never deleted. Put Back any time.", systemImage: "arrow.uturn.backward.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("BareMac only moves items to the Trash, and you can put them back at any time.")
    }
}

/// One sidebar place: its tabs on top, the selected screen below.
struct DestinationView: View {
    @Environment(AppModel.self) private var model
    let destination: Destination

    var body: some View {
        ModuleView(module: model.selection)
            .id(model.selection)
            .toolbar {
                if destination.modules.count > 1 {
                    ToolbarItem(placement: .principal) {
                        Picker(destination.title, selection: Binding(get: { model.selection }, set: { model.selection = $0 })) {
                            ForEach(destination.modules) { Text($0.tabTitle).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
    }
}

struct ModuleView: View {
    let module: Module

    var body: some View {
        content
    }

    @ViewBuilder
    private var content: some View {
        switch module {
        case .checkup: CheckupView()
        case .overview: OverviewView()
        case .systemJunk: SystemJunkView()
        case .developer: DeveloperView()
        case .leftovers: LeftoversView()
        case .trash: TrashView()
        case .uninstaller: UninstallerView()
        case .protection: ProtectionView()
        case .memory: MemoryView()
        case .maintenance: MaintenanceView()
        case .startupItems: StartupItemsView()
        case .largeFiles: LargeFilesView()
        case .duplicates: DuplicatesView()
        case .similarPhotos: SimilarPhotosView()
        case .cloud: CloudView()
        case .spaceMap: SpaceMapView()
        case .history: HistoryView()
        }
    }
}
