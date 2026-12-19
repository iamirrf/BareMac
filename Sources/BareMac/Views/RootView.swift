import AppKit
import BareMacCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(OnboardingView.key) private var hasOnboarded = false

    var body: some View {
        NavigationStack {
            DestinationView(destination: model.selection.destination)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            GlassTabBar()
                .padding(.top, 6)
                .padding(.bottom, 14)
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

/// The way around BareMac: seven places in one floating Liquid Glass bar at the
/// bottom of the window, like a tab bar on iPhone. The selected place carries a
/// soft pill that slides between tabs.
struct GlassTabBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        let current = model.selection.destination
        GlassGroup(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Destination.allCases) { destination in
                    TabBarButton(
                        destination: destination,
                        isSelected: destination == current,
                        busy: destination.modules.contains { model.isScanning($0) },
                        attention: attention(destination),
                        pill: pill
                    ) {
                        if reduceMotion {
                            model.open(destination)
                        } else {
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { model.open(destination) }
                        }
                    }
                }
            }
            .padding(5)
            .glass(.capsule, interactive: true)
        }
        .frame(maxWidth: .infinity)
    }

    /// A small dot on a tab when something there is worth a look.
    private func attention(_ destination: Destination) -> Bool {
        switch destination {
        case .cleanup: model.suggestedBytes >= 1_000_000_000
        case .protection: (model.protection.audit.value?.findings.contains { $0.level == .suspicious }) ?? false
        case .speed: model.monitor.memory.map { $0.pressure != .normal } ?? false
        default: false
        }
    }
}

private struct TabBarButton: View {
    let destination: Destination
    let isSelected: Bool
    let busy: Bool
    let attention: Bool
    let pill: Namespace.ID
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: destination.symbol)
                    .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
                    .symbolVariant(isSelected ? .fill : .none)
                    .frame(height: 22)
                    .overlay(alignment: .topTrailing) {
                        if busy {
                            ProgressView().controlSize(.mini).offset(x: 12, y: -4)
                        } else if attention {
                            Circle().fill(.orange).frame(width: 7, height: 7).offset(x: 6, y: -2)
                        }
                    }
                Text(destination.shortTitle)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(destination.tint) : AnyShapeStyle(.primary.opacity(0.78)))
            .frame(width: 82, height: 50)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(destination.tint.opacity(0.16))
                        .matchedGeometryEffect(id: "pill", in: pill)
                } else if hovering {
                    Capsule(style: .continuous).fill(.primary.opacity(0.06))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(destination.title) (⌘\(String(destination.shortcut.character)))")
        .accessibilityLabel(destination.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One place: its tabs on top, the selected screen below.
struct DestinationView: View {
    @Environment(AppModel.self) private var model
    let destination: Destination

    var body: some View {
        ModuleView(module: model.selection)
            .id(model.selection)
            .softTopEdge()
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
        case .network: NetworkView()
        case .battery: BatteryView()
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
