import AppKit
import BareMacCore
import SwiftUI

/// The app shell: the menu along the top, the selected place below it.
///
/// RootView also owns the two modal surfaces, the confirm sheet and the
/// error alert, and tells the model when the app becomes active so stale
/// scans can refresh.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(OnboardingView.key) private var hasOnboarded = false
    @State private var isDropping = false
    /// The window opens from black.
    @State private var hasOpened = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            StageView()
        }
        .overlay { if isDropping { DropHint().transition(.opacity) } }
        .overlay { Color.black.opacity(hasOpened ? 0 : 1).ignoresSafeArea().allowsHitTesting(false) }
        .onAppear { withAnimation(.easeOut(duration: 1.1)) { hasOpened = true } }
        .background { NeutralBackdrop(destination: model.place, stage: model.stage) }
        .background { WindowSetup() }
        .ignoresSafeArea()
        .foregroundStyle(Neutral.ivory)
        .tint(Neutral.sand)
        .preferredColorScheme(.dark)
        .dropDestination(for: URL.self) { urls, _ in
            guard let app = urls.first(where: { $0.pathExtension.lowercased() == "app" }) else { return false }
            Feedback.play(.on)
            model.showUninstaller(for: app)
            return true
        } isTargeted: { targeted in withAnimation(.smooth(duration: 0.2)) { isDropping = targeted } }
        .sheet(isPresented: sheetBinding) {
            ConfirmSheet().environment(model).neutralSheet()
        }
        .sheet(isPresented: Binding(get: { !hasOnboarded }, set: { _ in })) {
            OnboardingView().environment(model).neutralSheet()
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
            model.review(.leftovers)
        }
    }

    /// Dismissing the sheet while a clean is still at the confirm stage
    /// cancels that clean, so closing the sheet never leaves a staged
    /// clean waiting behind it.
    private var sheetBinding: Binding<Bool> {
        Binding(
            get: { model.clean.isPresentingSheet },
            set: { isPresented in
                if !isPresented, model.clean.stage == .confirming { model.clean.cancel(engine: model.engine) }
            }
        )
    }

    /// The alert shows exactly while the model carries an error message,
    /// and dismissing it clears that message.
    private var errorBinding: Binding<Bool> {
        Binding(get: { model.clean.errorMessage != nil }, set: { if !$0 { model.clean.errorMessage = nil } })
    }
}

extension View {
    func neutralSheet() -> some View {
        foregroundStyle(Neutral.ivory)
            .tint(Neutral.sand)
            .preferredColorScheme(.dark)
            .presentationBackground { SmallBackdrop() }
    }
}

/// Drag an app in from Finder to see everything that would go with it.
private struct DropHint: View {
    var body: some View {
        ZStack {
            Neutral.ink.opacity(0.72)
            VStack(spacing: 18) {
                Image(systemName: "shippingbox.and.arrow.backward").font(.system(size: 54, weight: .ultraLight)).foregroundStyle(Neutral.champagne)
                Text("Drop an app to uninstall it").font(.system(size: 28, weight: .light))
                Text("You see the list before anything moves.").font(.system(size: 15)).foregroundStyle(Neutral.ivory.opacity(0.6))
            }
            RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Neutral.goldFill, lineWidth: 1.5).shadow(color: Neutral.gold.opacity(0.8), radius: 12).padding(16)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Lets the window be dragged from any empty spot, and gives it a bar tall enough that the
/// close, minimise and zoom buttons line up with BareMac's own.
private struct WindowSetup: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            guard let window else { return }
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor(Neutral.ink)
            window.titlebarSeparatorStyle = .none
            if window.toolbar == nil {
                let toolbar = NSToolbar()
                toolbar.showsBaselineSeparator = false
                window.toolbar = toolbar
                window.toolbarStyle = .unified
            }
            alignButtons()
            for button in buttons {
                button.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(self, selector: #selector(buttonsMoved), name: NSView.frameDidChangeNotification, object: button)
            }
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(buttonsMoved), name: name, object: window)
            }
        }

        /// macOS places the three one after another, so this looks again once it has finished.
        @objc private func buttonsMoved() {
            alignButtons()
            DispatchQueue.main.async { [weak self] in self?.alignButtons() }
        }

        private var buttons: [NSButton] {
            [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window?.standardWindowButton($0) }
        }

        /// Puts the close, minimise and zoom buttons on the centre line of the menu, and keeps them
        /// there when macOS lays the window out again.
        private func alignButtons() {
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            for button in buttons {
                guard let bar = button.superview else { continue }
                let distance = TopBar.height / 2 - button.frame.height / 2
                let y = bar.isFlipped ? distance : bar.bounds.height - distance - button.frame.height
                if y >= 0, abs(button.frame.origin.y - y) > 0.5 { button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: y)) }
            }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

/// The way around: the side menu, laid along the top. The places come first; History and
/// Settings keep to the far end.
struct TopBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    static let height: CGFloat = 64

    var body: some View {
        // In a narrow window the far end drops its names, as the side menu did.
        ViewThatFits(in: .horizontal) {
            bar(isSlim: false)
            bar(isSlim: true)
        }
        .padding(.leading, 100)
        .padding(.trailing, 14)
        .frame(height: Self.height)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, Neutral.ivory.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1)
        }
    }

    private func bar(isSlim: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(Destination.allCases.filter { $0 != .history }) { item($0, isSlim: false) }
            Spacer(minLength: 12)
            item(.history, isSlim: isSlim)
            SettingsLink {
                MenuLabel(symbol: "gearshape", title: "Settings", isSlim: isSlim, isSelected: false, isBusy: false, needsLook: false, pill: pill)
            }
            .buttonStyle(QuietStyle())
            .help("Settings")
            .accessibilityLabel("Settings")
        }
    }

    private func item(_ destination: Destination, isSlim: Bool) -> some View {
        let isSelected = destination == model.place
        return Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.55)) { model.open(destination) }
        } label: {
            MenuLabel(
                symbol: destination.symbol, title: destination.title, isSlim: isSlim, isSelected: isSelected,
                isBusy: !isSelected && model.isWorking(destination), needsLook: needsLook(destination), pill: pill
            )
        }
        .buttonStyle(QuietStyle())
        .help("\(destination.title) (⌘\(String(destination.shortcut.character)))")
        .accessibilityLabel(destination.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A small dot when something there is worth a look.
    private func needsLook(_ destination: Destination) -> Bool {
        switch destination {
        case .cleanup: model.suggestedBytes >= 1_000_000_000
        case .protection: (model.protection.audit.value?.findings.contains { $0.level == .suspicious }) ?? false
        case .speed: model.monitor.memory.map { $0.pressure != .normal } ?? false
        default: false
        }
    }
}

/// One place in the menu: a light icon and its name, on a rounded glass tile when you're there.
private struct MenuLabel: View {
    let symbol: String
    let title: String
    let isSlim: Bool
    let isSelected: Bool
    let isBusy: Bool
    let needsLook: Bool
    let pill: Namespace.ID
    @State private var hovering = false

    private let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: isSelected ? .medium : .light))
                .frame(width: 26, height: 26)
                .overlay(alignment: .topTrailing) {
                    if isBusy {
                        ProgressView().controlSize(.mini).offset(x: 8, y: -6)
                    } else if needsLook {
                        Circle().fill(Neutral.ochre).frame(width: 6, height: 6).offset(x: 3, y: -1)
                    }
                }
            if !isSlim {
                Text(title).font(.system(size: 15, weight: isSelected ? .medium : .regular)).lineLimit(1).fixedSize()
            }
        }
        .foregroundStyle(Neutral.ivory.opacity(isSelected ? 1 : 0.72))
        .padding(.horizontal, 13)
        .frame(height: 48)
        .background {
            if isSelected {
                shape.fill(Neutral.ivory.opacity(0.10))
                    .glass(.rounded(15))
                    .matchedGeometryEffect(id: "pill", in: pill)
            } else if hovering {
                shape.fill(Neutral.ivory.opacity(0.06))
            }
        }
        .contentShape(shape)
        .onHover { hovering = $0 }
    }
}

/// Routes the selected module to its screen. Every module case maps to
/// exactly one view, so the switch stays exhaustive as modules are added.
struct ModuleView: View {
    let module: Module

    var body: some View {
        switch module {
        case .checkup: EmptyView()
        case .overview: OverviewView()
        case .systemJunk: SystemJunkView()
        case .developer: DeveloperView()
        case .leftovers: LeftoversView()
        case .installers: InstallersView()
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
