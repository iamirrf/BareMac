import BareMacCore
import SwiftUI

/// How deep you are in a section: its front page, a running scan, the results as a few
/// tiles, the full list behind one tile, and the two moments after Run: tidying and done.
enum Stage: Equatable {
    case hero, scanning, results, manager, tidying, done
}

extension Destination {
    struct Feature: Identifiable {
        var id: String { title }
        let symbol: String
        let title: String
        let module: Module
    }

    var line: String {
        switch self {
        case .checkup: "One look at your whole Mac."
        case .cleanup: "Clear out what apps leave behind."
        case .protection: "See what runs in the background."
        case .speed: "Keep your Mac quick."
        case .apps: "Remove apps, and all they left."
        case .files: "Find what fills your disk."
        case .history: "Everything moved, and the way back."
        }
    }

    var features: [Feature] {
        switch self {
        case .checkup: [
            Feature(symbol: "trash", title: "Cleanup", module: .systemJunk),
            Feature(symbol: "checkmark.shield", title: "Protection", module: .protection),
            Feature(symbol: "gauge.with.needle", title: "Speed", module: .memory),
        ]
        case .history: []
        case .protection: [Feature(symbol: "checkmark.shield", title: "Background Items", module: .protection)]
        case .apps: [Feature(symbol: "square.grid.2x2", title: "Uninstaller", module: .uninstaller)]
        default: modules.map { Feature(symbol: $0.symbol, title: $0.tabTitle, module: $0) }
        }
    }

    var scanTitle: String {
        switch self {
        case .history: "Open"
        case .speed: "Check"
        default: "Scan"
        }
    }

    var working: String {
        switch self {
        case .checkup: "Looking over your Mac…"
        case .cleanup: "Looking for junk…"
        case .protection: "Checking what runs…"
        case .speed: "Taking the pulse…"
        case .apps: "Reading your apps…"
        case .files: "Finding big files…"
        case .history: ""
        }
    }

    /// Where the two lights of the backdrop sit.
    var light: (key: UnitPoint, fill: UnitPoint) {
        switch self {
        case .checkup: (UnitPoint(x: 0.30, y: 0.48), UnitPoint(x: 1.00, y: 0.10))
        case .cleanup: (UnitPoint(x: 0.29, y: 0.52), UnitPoint(x: 0.82, y: 0.00))
        case .protection: (UnitPoint(x: 0.31, y: 0.44), UnitPoint(x: 0.10, y: 1.00))
        case .speed: (UnitPoint(x: 0.29, y: 0.54), UnitPoint(x: 1.00, y: 0.80))
        case .apps: (UnitPoint(x: 0.30, y: 0.48), UnitPoint(x: 0.96, y: 0.00))
        case .files: (UnitPoint(x: 0.28, y: 0.46), UnitPoint(x: 0.90, y: 1.00))
        case .history: (UnitPoint(x: 0.42, y: 0.48), UnitPoint(x: 0.00, y: 0.00))
        }
    }
}

// MARK: - Stage

struct StageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pointer: Double = 0

    var body: some View {
        let destination = model.place
        let stage = model.stage
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                // One object for the front page and the scan, so it glides between them.
                if stage != .results, stage != .manager {
                    let side = min(460, size.width * 0.42), isCentred = stage != .hero
                    SectionObject(destination: destination, isScanning: stage == .scanning || stage == .tidying, pointer: pointer)
                        .frame(width: side, height: side)
                        .background { Halo(isBreathing: stage == .scanning || stage == .tidying).padding(-side * 0.16) }
                        .overlay { if stage == .done, model.clean.report.map({ !$0.moved.isEmpty }) ?? true { Sparkles().padding(-side * 0.16) } }
                        .scaleEffect(stage == .done ? 0.74 : isCentred ? 0.82 : 1)
                        .id(destination)
                        .transition(.calm)
                        .position(x: isCentred ? size.width / 2 : size.width * 0.29,
                                  y: stage == .done ? size.height * 0.30 : isCentred ? size.height * 0.36 : size.height * 0.45)
                }

                switch stage {
                case .hero: HeroView(destination: destination).id(destination).transition(.calm)
                case .scanning: WorkingView(text: destination.working).transition(.calm)
                case .tidying: WorkingView(text: "Doing the quick fixes…").transition(.calm)
                case .done: DoneView().transition(.calm)
                case .results: ResultsView(destination: destination).id(destination).transition(.still)
                case .manager: ManagerView(destination: destination).transition(.still)
                }

                // One button all the way through, so Scan turns into Stop and then Clean in place.
                if let button = mainButton(destination, stage) {
                    RoundButton(title: button.title, isWorking: stage == .scanning, isEnabled: button.isEnabled, cue: button.cue, action: button.action)
                        .keyboardShortcut(button.shortcut)
                        .help(stage == .results ? "You see the list before anything moves" : "")
                        .position(x: size.width / 2, y: size.height - 86)
                        .transition(.still)
                }
            }
        }
        .onContinuousHover(coordinateSpace: .global) { phase in
            if case let .active(point) = phase, let width = NSApp.keyWindow?.frame.width, width > 0 {
                pointer = min(max(point.x / width * 2 - 1, -1), 1)
            } else {
                pointer = 0
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.85), value: stage)
        .animation(reduceMotion ? nil : .smooth(duration: 0.7), value: destination)
    }

    private struct MainButton {
        let title: String
        var isEnabled = true
        var cue = Feedback.Cue.tap
        var shortcut: KeyboardShortcut?
        let action: () -> Void
    }

    private func mainButton(_ destination: Destination, _ stage: Stage) -> MainButton? {
        switch stage {
        case .hero: MainButton(title: destination.scanTitle, cue: .start, shortcut: .defaultAction) { model.begin(destination) }
        case .scanning: MainButton(title: "Stop", shortcut: .cancelAction) { model.stopScan(destination) }
        // No Return key here: cleaning always takes a deliberate click.
        case .results where destination == .checkup: MainButton(title: "Run", isEnabled: model.willRun(.cleanup) || model.willRun(.speed)) { model.run() }
        case .results where destination.offersClean: MainButton(title: "Clean", isEnabled: model.canClean(.checkup)) { model.requestClean(.checkup) }
        case .done: MainButton(title: "Done", shortcut: .defaultAction) { model.closeDone() }
        default: nil
        }
    }
}

private extension Destination {
    var offersClean: Bool { self == .checkup || self == .cleanup }
}

extension AnyTransition {
    /// A slow push in, like a camera: what leaves drifts past you out of focus, and what
    /// comes next sharpens behind it. What leaves is gone first, so two texts never overlap.
    @MainActor static var calm: AnyTransition {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return still }
        return .asymmetric(
            insertion: .modifier(active: Focus(amount: 0, scale: 0.955), identity: Focus(amount: 1, scale: 1)).animation(.smooth(duration: 0.75).delay(0.14)),
            removal: .modifier(active: Focus(amount: 0, scale: 1.05), identity: Focus(amount: 1, scale: 1)).animation(.easeIn(duration: 0.2))
        )
    }

    /// The same timing without the camera, for lists, and for Reduce Motion.
    @MainActor static var still: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.4).delay(0.15)), removal: .opacity.animation(.easeIn(duration: 0.14)))
    }
}

private struct Focus: ViewModifier {
    let amount: Double
    let scale: Double

    func body(content: Content) -> some View {
        content.blur(radius: 16 * (1 - amount)).scaleEffect(scale).opacity(amount)
    }
}

private struct HeroView: View {
    @Environment(AppModel.self) private var model
    let destination: Destination

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                Text(destination.title)
                    .font(.system(size: 46, weight: .light))
                Text(destination.line)
                    .font(.system(size: 18))
                    .foregroundStyle(Neutral.ivory.opacity(0.62))
                    .padding(.top, 8)
                    .padding(.bottom, 26)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(destination.features) { feature in
                        FeatureRow(feature: feature) { model.review(feature.module) }
                    }
                }
                .padding(.leading, -10)
            }
            .frame(width: proxy.size.width * 0.40, alignment: .leading)
            .position(x: proxy.size.width * 0.755, y: proxy.size.height * 0.44)
        }
    }
}

private struct FeatureRow: View {
    let feature: Destination.Feature
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: feature.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .glass(.rounded(10))
                Text(feature.title).font(.system(size: 16, weight: .medium))
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .opacity(hovering ? 0.7 : 0)
            }
            .foregroundStyle(Neutral.ivory)
            .padding(.vertical, 5)
            .padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Neutral.ivory.opacity(hovering ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietStyle())
        .onHover { hovering = $0 }
    }
}

private struct WorkingView: View {
    let text: String

    var body: some View {
        GeometryReader { proxy in
            Text(text)
                .font(.system(size: 38, weight: .light))
                .position(x: proxy.size.width / 2, y: proxy.size.height * 0.70)
        }
    }
}

// MARK: - Done

/// How the Run went: one number, one line, and the way back.
private struct DoneView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let report = model.clean.report
        GeometryReader { proxy in
            VStack(spacing: 10) {
                Text(title(report)).font(.system(size: 38, weight: .light)).monospacedDigit()
                Text(line(report)).font(.system(size: 16)).foregroundStyle(Neutral.ivory.opacity(0.62)).lineLimit(2).multilineTextAlignment(.center)
                if let report, !report.moved.isEmpty {
                    HStack(spacing: 10) {
                        Button("Put Back") {
                            model.restore(report.moved.map(\.record))
                            model.closeDone()
                        }
                        .clearButton()
                        Button("Open Trash") { Workspace.openTrash(home: model.environment.home) }.clearButton()
                    }
                    .padding(.top, 6)
                }
            }
            .frame(width: min(640, proxy.size.width - 80))
            .position(x: proxy.size.width / 2, y: proxy.size.height * 0.665)
        }
    }

    private func title(_ report: CleanReport?) -> String {
        if let report, !report.moved.isEmpty { return "\(Format.bytes(report.movedBytes)) cleaned up." }
        return model.fixesDone > 0 ? "All done." : "Nothing was moved."
    }

    private func line(_ report: CleanReport?) -> String {
        let fixes = model.fixesDone > 0 ? " \(Format.count(model.fixesDone, "quick fix", "quick fixes")) done." : ""
        guard let report else { return fixes.trimmingCharacters(in: .whitespaces) }
        if let failure = report.failures.first {
            return "\(Format.count(report.failures.count, "item")) stayed: \(failure.reason)" + fixes
        }
        return "It's in the Trash. Empty the Trash to get the space back." + fixes
    }
}

/// One slow burst of light when something got done: two rings opening, a few gold sparks.
private struct Sparkles: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.0

    var body: some View {
        Burst(progress: progress)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.timingCurve(0.16, 0.62, 0.36, 1, duration: 2.2).delay(0.2)) { progress = 1 }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Drawn again for every step, because a spark starts and ends dark and SwiftUI would
/// otherwise see no change to animate.
private struct Burst: View, @MainActor Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let light = sin(.pi * progress)
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                ForEach(0..<2, id: \.self) { index in
                    Circle().stroke(Neutral.champagne, lineWidth: 1.5)
                        .blur(radius: 1)
                        .scaleEffect(0.60 + (0.26 + 0.10 * Double(index)) * progress)
                        .opacity(0.6 * light)
                }
                ForEach(0..<18, id: \.self) { index in
                    let angle = Double(index) / 18 * 2 * .pi + Double(index % 3) * 0.17
                    let reach = side * (0.29 + (0.07 + 0.035 * Double((index * 7) % 4)) * progress)
                    Image(systemName: "sparkle")
                        .font(.system(size: CGFloat(9 + (index * 5) % 11)))
                        .foregroundStyle(Neutral.champagne)
                        .shadow(color: Neutral.amber, radius: 6)
                        .rotationEffect(.degrees(30 * progress))
                        .scaleEffect(0.3 + 0.7 * light)
                        .opacity(light)
                        .offset(x: cos(angle) * reach, y: sin(angle) * reach)
                }
            }
            .frame(width: side, height: side)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}

// MARK: - Results

struct ResultTile: Identifiable {
    struct Tick {
        let isOn: Bool
        let toggle: () -> Void
    }

    var id: String { label }
    /// The small name at the top. With nothing measured yet it's the only text, and large.
    let label: String
    var value = ""
    var note = ""
    /// The rendered object, by file name.
    let art: String
    var tick: Tick?
    let action: () -> Void
}

private struct ResultsView: View {
    @Environment(AppModel.self) private var model
    let destination: Destination

    var body: some View {
        let tiles = tiles
        VStack(spacing: 0) {
            Text(headline)
                .font(.system(size: 32, weight: .light))
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            Spacer(minLength: 18)
            TileGrid(tiles: tiles).frame(maxWidth: 1080, maxHeight: tiles.count > 3 ? 432 : 300)
            Spacer(minLength: 18)
            Color.clear.frame(height: destination.offersClean ? 150 : 40)
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            IconButton(symbol: "arrow.clockwise", help: "Scan again") { model.begin(destination) }
                .padding(.trailing, 36)
                .padding(.top, 14)
        }
    }

    private var headline: String {
        switch destination {
        case .checkup: return CheckupStatus.compute(model: model).headline + "."
        case .cleanup:
            let bytes = model.suggestedBytes
            return bytes > 0 ? "\(Format.bytes(bytes)) can go." : "Nice and clean."
        case .protection:
            guard let suspicious else { return "Not checked yet." }
            return suspicious == 0 ? "Nothing suspicious." : "\(Format.count(suspicious, "item")) to look at."
        case .speed: return model.monitor.memory.map { MemoryView.pressureTitle($0.pressure) + "." } ?? "Running well."
        case .apps: return model.unusedAppCount == 0 ? "Every app is in use." : "\(Format.count(model.unusedAppCount, "app")) you may not need."
        case .files: return model.largeFiles.result.map { $0.totalBytes > 0 ? "\(Format.bytes($0.totalBytes)) in large files." : "No large files." } ?? "Your files."
        case .history: return ""
        }
    }

    /// nil until the background items were checked.
    private var suspicious: Int? { model.protection.audit.value?.findings.filter { $0.level == .suspicious }.count }

    private func tile(_ label: String, _ value: String, _ note: String, art: String, _ module: Module) -> ResultTile {
        ResultTile(label: label, value: value, note: note, art: art) { model.review(module) }
    }

    private func protection(_ label: String) -> ResultTile {
        let value = suspicious.map { $0 == 0 ? "Clear" : "\($0)" } ?? "—"
        return tile(label, value, suspicious.map { $0 == 0 ? "nothing suspicious" : "to look at" } ?? "not checked", art: "protection", .protection)
    }

    private func tick(_ part: Destination, isOffered: Bool) -> ResultTile.Tick? {
        isOffered ? ResultTile.Tick(isOn: model.willRun(part)) { model.toggleRun(part) } : nil
    }

    private var tiles: [ResultTile] {
        let monitor = model.monitor
        switch destination {
        case .checkup:
            let due = model.speedTasksDue.count, ready = model.checked(for: .checkup)
            var cleanup = tile("Cleanup", size(ready.count > 0 ? ready.bytes : model.suggestedBytes), model.suggestedBytes > 0 ? "can go" : "to clean", art: "cleanup", .systemJunk)
            cleanup.tick = tick(.cleanup, isOffered: ready.count > 0)
            var speed = tile("Speed", due == 0 ? "Fine" : "\(due)", due == 0 ? "nothing to fix" : due == 1 ? "quick fix to run" : "quick fixes to run", art: "speed", .maintenance)
            speed.tick = tick(.speed, isOffered: due > 0)
            return [
                cleanup, protection("Protection"), speed,
                apps("Apps", "unused", art: "apps", .unused),
                tile("Files", model.disk.map { Format.bytes($0.availableForImportantUsageBytes) } ?? "—", "free", art: "files", .largeFiles),
            ]
        case .cleanup:
            let developer = model.developer.result.map { $0.suggestedBytes > 0 ? $0.suggestedBytes : $0.cleanableBytes }
            return [
                tile("System Junk", size(model.junk.result?.cleanableBytes), "caches and logs", art: "cleanup", .systemJunk),
                tile("Developer & AI", size(developer), "build data and models", art: "tile-developer", .developer),
                tile("App Leftovers", size(model.leftovers.result?.cleanableBytes), "from removed apps", art: "tile-leftovers", .leftovers),
                tile("Installers", size(model.installers.result?.cleanableBytes), "disk images and packages", art: "tile-box", .installers),
                tile("Trash", model.trash.result.map { $0.isReadable ? size($0.total.allocatedBytes) : "Locked" } ?? "—", "waiting to be emptied", art: "tile-trash", .trash),
            ]
        case .protection:
            let background = model.protection.audit.value?.findings.count ?? 0
            let startup = model.startup.result.map { $0.userAgents.filter { $0.isEnabled == true }.count } ?? 0
            return [
                protection("Background Check"),
                tile("Background Items", "\(background)", "can run by themselves", art: "tile-gear", .protection),
                tile("Startup", "\(startup)", "start when you log in", art: "tile-startup", .startupItems),
            ]
        case .speed:
            let due = model.speedTasksDue.count
            let startup = model.startup.result.map { "\($0.userAgents.filter { $0.isEnabled == true }.count)" } ?? "—"
            return [
                tile("Memory", monitor.memory.map { Format.percent($0.usedFraction) } ?? "—", "in use", art: "tile-chip", .memory),
                tile("Network", monitor.wifi.map { $0.rssi == nil ? "Offline" : $0.signal.rawValue.capitalized } ?? "Wired", monitor.wifi?.rssi == nil ? "Wi-Fi" : "signal", art: "tile-network", .network),
                tile("Battery", monitor.battery.map { "\($0.percent)%" } ?? "Power", monitor.battery.map { $0.isCharging ? "charging" : "charged" } ?? "plugged in", art: "tile-battery", .battery),
                tile("Maintenance", due == 0 ? "Done" : "\(due)", due == 0 ? "nothing due" : due == 1 ? "quick fix due" : "quick fixes due", art: "tile-wrench", .maintenance),
                tile("Startup", startup, "start when you log in", art: "tile-startup", .startupItems),
            ]
        case .apps:
            return [
                apps("Unused", "no sign of use in six months", art: "tile-moon", .unused),
                apps("All Apps", "installed", art: "apps", .all),
                apps("App Store", "from the App Store", art: "tile-bag", .appStore),
                apps("Intel", "made for Intel Macs", art: "tile-chip", .intel),
            ]
        case .files:
            return [
                tile("Storage", model.disk.map { Format.bytes($0.availableForImportantUsageBytes) } ?? "—", "free", art: "tile-drive", .overview),
                tile("Large Files", size(model.largeFiles.result?.totalBytes), "in big files", art: "tile-document", .largeFiles),
                tile("Duplicates", model.duplicates.result.map { size($0.reclaimableBytes) } ?? "", "in extra copies", art: "tile-copies", .duplicates),
                tile("Similar Photos", "", "", art: "tile-photos", .similarPhotos),
                tile("iCloud", "", "", art: "tile-cloud", .cloud),
                tile("Space Map", "", "", art: "tile-blocks", .spaceMap),
            ]
        case .history: return []
        }
    }

    private func apps(_ label: String, _ note: String, art: String, _ filter: UninstallerStore.Filter) -> ResultTile {
        ResultTile(label: label, value: "\(model.uninstaller.count(filter, in: model.inventory.value?.apps ?? []))", note: note, art: art) {
            model.uninstaller.filter = filter
            model.review(.uninstaller)
        }
    }

    private func size(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        return bytes == 0 ? "None" : Format.bytes(bytes)
    }
}

/// Up to three tiles in a row, the fuller row on top.
private struct TileGrid: View {
    let tiles: [ResultTile]

    var body: some View {
        let top = tiles.count <= 3 ? tiles.count : (tiles.count + 1) / 2
        VStack(spacing: 16) {
            row(Array(tiles.prefix(top)))
            if top < tiles.count { row(Array(tiles.dropFirst(top))) }
        }
    }

    private func row(_ tiles: [ResultTile]) -> some View {
        HStack(spacing: 16) { ForEach(tiles) { tile in TileCard(tile: tile, order: self.tiles.firstIndex { $0.id == tile.id } ?? 0) } }
    }
}

/// A card you could pick up: the object leans out of its corner, light gathers behind it,
/// and the whole thing tips a little toward the pointer.
private struct TileCard: View {
    let tile: ResultTile
    /// Cards arrive one after another, in reading order.
    var order = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false
    @State private var hovering = false
    @State private var lean = CGSize.zero

    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Button(action: tile.action) { face(proxy.size) }
                    .buttonStyle(QuietStyle(scale: 0.985))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tile.value.isEmpty ? tile.label : "\(tile.label): \(tile.value) \(tile.note)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { tile.action() }
                if let tick = tile.tick {
                    Button {
                        Feedback.play(tick.isOn ? .off : .on)
                        tick.toggle()
                    } label: { TickMark(isOn: tick.isOn) }
                        .buttonStyle(.plain)
                        .padding(EdgeInsets(top: 15, leading: 15, bottom: 0, trailing: 0))
                        .help("Include in Run")
                        .accessibilityLabel("Include \(tile.label) in Run")
                        .accessibilityAddTraits(tick.isOn ? .isSelected : [])
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case let .active(point):
                    hovering = true
                    lean = CGSize(width: point.x / max(proxy.size.width, 1) * 2 - 1, height: point.y / max(proxy.size.height, 1) * 2 - 1)
                case .ended:
                    hovering = false
                    lean = .zero
                }
            }
        }
        .rotation3DEffect(.degrees(reduceMotion ? 0 : lean.width * 2.6), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .rotation3DEffect(.degrees(reduceMotion ? 0 : -lean.height * 2.6), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: lean)
        .animation(.smooth(duration: 0.4), value: hovering)
        .rotation3DEffect(.degrees(hasArrived || reduceMotion ? 0 : -14), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
        .offset(y: hasArrived || reduceMotion ? 0 : 34)
        .opacity(hasArrived ? 1 : 0)
        .onAppear { withAnimation(.smooth(duration: 0.8).delay(0.12 + 0.07 * Double(order))) { hasArrived = true } }
    }

    /// Words on the left, the whole object on the right, so neither ever covers the other.
    private func face(_ size: CGSize) -> some View {
        let art = CGSize(width: min(size.width * 0.46, 236), height: min(size.height - 36, 218))
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                if !tile.value.isEmpty {
                    Text(tile.label)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Neutral.ivory.opacity(0.72))
                        .padding(.leading, tile.tick == nil ? 0 : 26)
                }
                Spacer(minLength: 0)
                Text(tile.value.isEmpty ? tile.label : tile.value)
                    .font(.system(size: tile.value.isEmpty ? 22 : 34, weight: tile.value.isEmpty ? .regular : .light))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                if !tile.value.isEmpty {
                    Text(tile.note).font(.system(size: 13)).foregroundStyle(Neutral.ivory.opacity(0.56)).minimumScaleFactor(0.85)
                }
                HStack(spacing: 4) {
                    Text("Review").font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).offset(x: hovering ? 2 : 0)
                }
                .foregroundStyle(hovering ? Neutral.champagne : Neutral.ivory.opacity(0.62))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(Neutral.gold.opacity(hovering ? 0.20 : 0.07)))
                .overlay(Capsule().strokeBorder(Neutral.gold.opacity(hovering ? 0.55 : 0.20)))
                .padding(.top, 14)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            TileArt(name: tile.art)
                .frame(width: art.width, height: art.height)
                .shadow(color: .black.opacity(0.5), radius: 16, x: -3, y: 12)
                .scaleEffect(hovering ? 1.045 : 1)
                .offset(x: lean.width * 5, y: lean.height * 5)
                .background {
                    Circle().fill(RadialGradient(colors: [Neutral.amber.opacity(hovering ? 0.34 : 0.17), Neutral.amber.opacity(0)], center: .center, startRadius: 0, endRadius: art.height * 0.80))
                        .frame(width: art.height * 1.6, height: art.height * 1.6)
                }
        }
        .padding(EdgeInsets(top: 18, leading: 20, bottom: 18, trailing: 18))
        .frame(width: size.width, height: size.height)
        .card(24, isLit: hovering)
        .clipShape(shape)
        .shadow(color: .black.opacity(hovering ? 0.55 : 0.35), radius: hovering ? 26 : 16, y: hovering ? 14 : 9)
        .foregroundStyle(Neutral.ivory)
        .contentShape(shape)
    }
}

/// One rendered object, cut to its outline so it fills whatever space it gets.
struct TileArt: View {
    let name: String
    @State private var picture: CGImage?

    var body: some View {
        ZStack {
            if let picture { Image(decorative: picture, scale: 2).resizable().interpolation(.high).scaledToFit().transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.25), value: picture == nil)
        .task(id: name) { picture = await ObjectArt.shared.still(name) }
    }
}

// MARK: - Manager

/// The full list behind a tile. Groups on the left, the list on the right.
private struct ManagerView: View {
    @Environment(AppModel.self) private var model
    let destination: Destination

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Text(model.selection.title).font(.system(size: 15, weight: .semibold))
                HStack {
                    Button { model.back() } label: { Label("Back", systemImage: "chevron.left") }
                        .clearButton()
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    if model.selection.canScan, model.selection != .maintenance {
                        IconButton(symbol: model.isScanning(model.selection) ? "stop.fill" : "arrow.clockwise",
                                   help: model.isScanning(model.selection) ? "Stop" : "Scan again") {
                            if model.isScanning(model.selection) { model.stop(model.selection) } else { model.scan(model.selection) }
                        }
                    }
                }
            }
            .frame(height: 36)

            HStack(spacing: 0) {
                if destination.modules.count > 1 {
                    VStack(spacing: 4) {
                        ForEach(destination.modules) { module in
                            GroupRow(module: module, value: model.badge(for: module), isSelected: module == model.selection) { model.review(module) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(width: 196)
                    Rectangle().fill(Neutral.ivory.opacity(0.08)).frame(width: 1)
                }
                ModuleView(module: model.selection)
                    .id(model.selection)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(LinearGradient(colors: [.black.opacity(0.26), .black.opacity(0.38)], startPoint: .top, endPoint: .bottom)))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(
                LinearGradient(colors: [Neutral.ivory.opacity(0.30), Neutral.ivory.opacity(0.06)], startPoint: .top, endPoint: .bottom)))
        }
        .padding(EdgeInsets(top: 6, leading: 18, bottom: 18, trailing: 18))
    }
}

private struct GroupRow: View {
    let module: Module
    let value: String?
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(module.tabTitle).font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                if let value { Text(value).font(.system(size: 11)).foregroundStyle(Neutral.ivory.opacity(0.5)).monospacedDigit() }
            }
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Neutral.ivory.opacity(hovering && !isSelected ? 0.06 : 0)))
            .rowHighlight(isSelected)
        }
        .buttonStyle(QuietStyle())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
