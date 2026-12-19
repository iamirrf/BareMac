import BareMacCore
import Foundation
import Observation

/// The app's single source of truth. Every number it publishes was measured.
@MainActor @Observable
final class AppModel {
    let environment: ScanEnvironment
    let policy: SafetyPolicy
    let log: ActionLog
    let engine: FileEngine

    var selection: Module = .checkup {
        didSet { lastModule[selection.destination] = selection }
    }
    /// The tab last open in each sidebar place, so coming back opens it again.
    private(set) var lastModule: [Destination: Module] = [:]

    func open(_ destination: Destination) {
        selection = lastModule[destination] ?? destination.modules[0]
    }
    private(set) var hasFullDiskAccess = false
    private(set) var disk: DiskSnapshot?
    private(set) var runningApps: Set<String> = []
    /// A short message shown after restoring, for example "Put back 3 items."
    var notice: String?
    /// Paths the user asked every scan to leave out.
    private(set) var ignoreList: IgnoreList

    let inventory = ScanTask<AppInventory>()
    let junk = SystemJunkStore()
    let network = NetworkStore()
    let developer = DeveloperStore()
    let leftovers = LeftoversStore()
    let uninstaller = UninstallerStore()
    let largeFiles = LargeFilesStore()
    let duplicates = DuplicatesStore()
    let trash = TrashStore()
    let startup = StartupStore()
    let spaceMap = SpaceMapStore()
    let history = HistoryStore()
    let clean = CleanCoordinator()
    let monitor = SystemMonitor()
    let maintenance = MaintenanceStore()
    let protection = ProtectionStore()
    let similarPhotos = SimilarPhotosStore()
    let cloud = CloudStore()
    let maintenanceLog: MaintenanceLog

    @ObservationIgnored private var started = false
    @ObservationIgnored private var trashWatcher: TrashWatcher?

    convenience init() {
        #if DEBUG
        self.init(environment: DebugModes.environment())
        #else
        self.init(environment: .live())
        #endif
    }

    init(environment: ScanEnvironment) {
        self.environment = environment
        policy = SafetyPolicy(environment: environment)
        log = ActionLog(fileURL: ActionLog.defaultURL(home: environment.home))
        engine = FileEngine(policy: policy, log: log)
        maintenanceLog = MaintenanceLog(fileURL: MaintenanceLog.defaultURL(home: environment.home))
        ignoreList = IgnoreList.load(from: IgnoreList.defaultURL(home: environment.home))
    }

    func ignore(_ url: URL) {
        ignoreList.add(url)
        try? ignoreList.save(to: IgnoreList.defaultURL(home: environment.home))
    }

    func unignore(_ path: String) {
        ignoreList.remove(path)
        try? ignoreList.save(to: IgnoreList.defaultURL(home: environment.home))
    }

    var context: ScanContext {
        ScanContext(
            environment: environment, policy: policy, inventory: inventory.value,
            runningApps: runningApps, hasFullDiskAccess: hasFullDiskAccess, log: log,
            ignored: ignoreList
        )
    }

    // MARK: Lifecycle

    /// First launch: measure the disk, then run the quick, read-only scans.
    func start() async {
        guard !started else { return }
        started = true
        refreshDisk()
        refreshPermissions()
        history.reload(log: log)
        await refreshRunningApps()
        loadInventory { [weak self] in self?.scanQuickModules() }
        let watcher = TrashWatcher(home: environment.home) { [weak self] _ in
            guard let self else { return }
            self.loadInventory { [weak self] in
                guard let self else { return }
                self.leftovers.scan(self.context)
            }
        }
        watcher.start()
        trashWatcher = watcher
        watchAccess()
        startAutoScan()
    }

    private var accessWatch: Task<Void, Never>?
    private var autoScanLoop: Task<Void, Never>?

    // MARK: Smart Scan

    /// Quick, harmless upkeep Smart Scan runs when it hasn't run in 30 days. No
    /// password, nothing removed: they only ask macOS to refresh its own lists.
    var speedTasksDue: [MaintenanceTask] {
        MaintenanceTask.all().filter { task in
            [.reregisterApps, .resetQuickLook].contains(task.id) && !task.needsAdmin
                && (maintenance.lastRuns[task.id].map { Date().timeIntervalSince($0.date) > 30 * 86_400 } ?? true)
        }
    }

    /// Apps not opened in six months, once their facts are read.
    var unusedAppCount: Int {
        (inventory.value?.apps ?? []).filter { uninstaller.facts[$0.id]?.isUnused() ?? false }.count
    }

    /// Smart Scan's Run: the quick upkeep tasks first, then the cleanup review
    /// sheet. Nothing is moved until the sheet is confirmed.
    func runSmartScan(cleanup: Bool, speed: Bool) {
        if speed { maintenance.performAll(speedTasksDue, log: maintenanceLog) }
        if cleanup { requestClean(.checkup) }
    }

    /// Scans on a schedule while BareMac is open or in the menu bar. It only
    /// measures, then sends one notification if something is worth a look.
    private func startAutoScan() {
        autoScanLoop?.cancel()
        autoScanLoop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                await self?.autoScanIfDue()
            }
        }
    }

    private func autoScanIfDue() async {
        guard let interval = AutoScan.current.interval else { return }
        let last = UserDefaults.standard.object(forKey: AutoScan.lastKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) >= interval, !isScanning(.checkup), !clean.isPresentingSheet else { return }
        scan(.checkup)
        try? await Task.sleep(for: .seconds(2))
        for _ in 0..<900 where isScanning(.checkup) { try? await Task.sleep(for: .seconds(1)) }
        let bytes = suggestedBytes
        let suspicious = protection.audit.value?.findings.filter { $0.level == .suspicious }.count ?? 0
        guard bytes >= 500_000_000 || suspicious > 0 else { return }
        var lines: [String] = []
        if bytes > 0 { lines.append("\(Format.bytes(bytes)) of caches and leftovers can go.") }
        if suspicious > 0 { lines.append("\(Format.count(suspicious, "background item")) looks suspicious.") }
        AutoScan.notify(lines.joined(separator: " "))
    }

    /// Full Disk Access can be switched on in System Settings while BareMac is open,
    /// and macOS sends no notice. So BareMac checks for itself: every two seconds
    /// while access is missing, every thirty once it's on. A change rescans every
    /// screen that depends on it, right away.
    private func watchAccess() {
        accessWatch?.cancel()
        accessWatch = Task { [weak self] in
            while !Task.isCancelled {
                let interval: Duration = (self?.hasFullDiskAccess ?? true) ? .seconds(30) : .seconds(2)
                try? await Task.sleep(for: interval)
                self?.recheckAccess()
            }
        }
    }

    private func recheckAccess() {
        let hadAccess = hasFullDiskAccess
        refreshPermissions()
        guard hasFullDiskAccess != hadAccess else { return }
        if hasFullDiskAccess {
            notice = "Full Disk Access is on. BareMac is measuring everything again."
        }
        trashWatcher?.stop()
        trashWatcher?.start()
        refreshDisk()
        loadInventory { [weak self] in self?.scanQuickModules() }
    }

    /// Coming back to BareMac (for example from System Settings) re-checks permissions.
    func didBecomeActive() {
        guard started else { return }
        refreshDisk()
        recheckAccess()
    }

    func refreshDisk() {
        disk = try? DiskSnapshot.current(for: environment.home)
    }

    func refreshPermissions() {
        hasFullDiskAccess = Permissions.hasFullDiskAccess(home: environment.home)
    }

    func refreshRunningApps() async {
        runningApps = await Task.detached { RunningApps.bundleIdentifiers() }.value
    }

    func loadInventory(then: (@MainActor () -> Void)? = nil) {
        let environment = environment
        inventory.run({ _ in AppInventory.scan(environment: environment) }) { _ in then?() }
    }

    private func scanQuickModules() {
        junk.scan(context)
        developer.scan(context)
        protection.scan(context)
        leftovers.scan(context)
        trash.scan(context)
        startup.scan(context)
    }

    // MARK: Scanning

    func scan(_ module: Module) {
        switch module {
        case .checkup:
            refreshDisk()
            refreshPermissions()
            maintenance.reload(log: maintenanceLog)
            UserDefaults.standard.set(Date(), forKey: AutoScan.lastKey)
            Task {
                await refreshRunningApps()
                await monitor.sample()
                loadInventory { [weak self] in
                    guard let self else { return }
                    self.scanQuickModules()
                    self.uninstaller.loadFacts(self.inventory.value?.apps ?? [])
                }
            }
        case .overview:
            refreshDisk()
            refreshPermissions()
            Task {
                await refreshRunningApps()
                loadInventory { [weak self] in self?.scanQuickModules() }
            }
        case .systemJunk:
            Task {
                await refreshRunningApps()
                junk.scan(context)
            }
        case .developer:
            Task {
                await refreshRunningApps()
                loadInventory { [weak self] in
                    guard let self else { return }
                    self.developer.scan(self.context)
                }
            }
        case .leftovers:
            loadInventory { [weak self] in
                guard let self else { return }
                self.leftovers.scan(self.context)
            }
        case .trash:
            trash.scan(context)
        case .uninstaller:
            Task {
                await refreshRunningApps()
                loadInventory { [weak self] in
                    guard let self, self.uninstaller.selectedAppID != nil else { return }
                    self.uninstaller.rescan(self.context)
                }
            }
        case .protection:
            protection.scan(context)
        case .memory, .battery:
            Task { await monitor.sample() }
        case .network:
            network.check()
        case .maintenance:
            maintenance.reload(log: maintenanceLog)
        case .startupItems:
            startup.scan(context)
        case .largeFiles:
            largeFiles.scan(context)
        case .duplicates:
            duplicates.scan(context)
        case .similarPhotos:
            similarPhotos.scan(context)
        case .cloud:
            cloud.scan(context)
        case .spaceMap:
            spaceMap.scan(context)
        case .history:
            history.reload(log: log)
        }
    }

    func stop(_ module: Module) {
        switch module {
        case .checkup, .overview:
            inventory.cancel(); junk.task.cancel(); developer.task.cancel(); leftovers.task.cancel(); trash.task.cancel(); protection.audit.cancel()
        case .systemJunk: junk.task.cancel()
        case .developer: developer.task.cancel()
        case .leftovers: leftovers.task.cancel()
        case .trash: trash.task.cancel()
        case .uninstaller: uninstaller.footprint.cancel()
        case .protection: protection.audit.cancel()
        case .memory, .maintenance, .network, .battery: break
        case .startupItems: startup.task.cancel()
        case .largeFiles: largeFiles.task.cancel()
        case .duplicates: duplicates.task.cancel()
        case .similarPhotos: similarPhotos.task.cancel()
        case .cloud: cloud.task.cancel()
        case .spaceMap: spaceMap.task.cancel()
        case .history: break
        }
    }

    func isScanning(_ module: Module) -> Bool {
        switch module {
        case .checkup: inventory.isRunning || junk.task.isRunning || developer.task.isRunning || leftovers.task.isRunning || protection.audit.isRunning
        case .overview: inventory.isRunning || junk.task.isRunning || leftovers.task.isRunning || trash.task.isRunning
        case .systemJunk: junk.task.isRunning
        case .developer: developer.task.isRunning
        case .leftovers: leftovers.task.isRunning || (inventory.isRunning && leftovers.task.value == nil)
        case .trash: trash.task.isRunning
        case .uninstaller: uninstaller.footprint.isRunning || inventory.isRunning
        case .protection: protection.audit.isRunning
        case .memory, .maintenance, .battery: false
        case .network: network.isChecking
        case .startupItems: startup.task.isRunning
        case .largeFiles: largeFiles.task.isRunning
        case .duplicates: duplicates.task.isRunning
        case .similarPhotos: similarPhotos.task.isRunning
        case .cloud: cloud.task.isRunning
        case .spaceMap: spaceMap.task.isRunning
        case .history: false
        }
    }

    // MARK: Cleaning

    func checked(for module: Module) -> (count: Int, bytes: Int64) {
        switch module {
        case .checkup:
            (checkupItems.count, checkupItems.totalBytes)
        case .systemJunk: (junk.checkedItems.count, junk.checkedBytes)
        case .developer: (developer.checkedItems.count, developer.checkedBytes)
        case .leftovers: (leftovers.checkedItems.count, leftovers.checkedBytes)
        case .uninstaller: (uninstaller.checkedItems.count, uninstaller.checkedBytes)
        case .largeFiles: (largeFiles.checkedItems.count, largeFiles.checkedBytes)
        case .duplicates: (duplicates.checkedItems.count, duplicates.checkedBytes)
        case .similarPhotos: (similarPhotos.checkedItems.count, similarPhotos.checkedBytes)
        default: (0, 0)
        }
    }

    func canClean(_ module: Module) -> Bool {
        module.canClean && checked(for: module).count > 0 && !clean.isPresentingSheet && !isScanning(module)
    }

    /// Opens the confirmation sheet with the exact, freshly measured list.
    func requestClean(_ module: Module) {
        guard canClean(module) else { return }
        let request: CleanRequest
        switch module {
        case .checkup:
            request = CleanRequest(origin: Module.checkup.title, entries: checkupItems.map(CleanRequest.Entry.init))
        case .systemJunk: request = junk.request()
        case .developer: request = developer.request()
        case .leftovers: request = leftovers.request()
        case .uninstaller: request = uninstaller.request()
        case .largeFiles: request = largeFiles.request()
        case .duplicates: request = duplicates.request()
        case .similarPhotos: request = similarPhotos.request()
        default: return
        }
        clean.begin(request, from: module, engine: engine) { [weak self] report in
            self?.didClean(report, in: module)
        }
    }

    private func didClean(_ report: CleanReport, in module: Module) {
        history.reload(log: log)
        refreshDisk()
        trash.scan(context)
        switch module {
        case .checkup:
            scan(.checkup)
        case .uninstaller:
            uninstaller.clearSelection()
            loadInventory { [weak self] in
                guard let self else { return }
                self.leftovers.scan(self.context)
            }
        default:
            scan(module)
        }
    }

    /// Moves items BareMac put in the Trash back to where they were.
    func restore(_ records: [ActionRecord]) {
        guard !records.isEmpty else { return }
        Task {
            let report = await engine.restore(records)
            history.reload(log: log)
            refreshDisk()
            trash.scan(context)
            let restored = report.restored.count
            if report.failures.isEmpty {
                notice = "Put back \(Format.count(restored, "item")) where \(restored == 1 ? "it was" : "they were")."
            } else {
                let reason = report.failures.first?.reason ?? ""
                notice = "Put back \(Format.count(restored, "item")). \(Format.count(report.failures.count, "item")) couldn't go back: \(reason)"
            }
            let origins = Set(report.restored.map(\.origin))
            for module in Module.allCases where origins.contains(module.title) && module.canScan {
                scan(module)
            }
            if origins.contains(Module.uninstaller.title) { loadInventory() }
        }
    }

    // MARK: Numbers for the sidebar and overview

    /// What the Check-up offers to move: suggested caches, logs, build data and leftovers.
    var checkupSuggestedBytes: Int64 { suggestedBytes }

    /// What BareMac suggests moving from System Junk, Developer & AI and App Leftovers, measured.
    /// A cache can show up both as System Junk and as an app's leftover, so the
    /// combined list counts each file once.
    var suggestedBytes: Int64 {
        let all = (junk.result?.allItems ?? []) + (developer.result?.allItems ?? []) + (leftovers.result?.groups.flatMap(\.items) ?? [])
        return all.filter(\.isSuggested).uniqueByPath().totalBytes
    }

    /// What Check-up moves: the ticked items of its three screens, each file once.
    var checkupItems: [FoundItem] {
        (junk.checkedItems + developer.checkedItems + leftovers.checkedItems).uniqueByPath()
    }

    func badge(for module: Module) -> String? {
        switch module {
        case .systemJunk: junk.result.map { Format.bytes($0.suggestedBytes) }
        case .developer: developer.result.flatMap { $0.cleanableBytes > 0 ? Format.bytes($0.suggestedBytes) : nil }
        case .leftovers: leftovers.result.flatMap { $0.cleanableBytes > 0 ? Format.bytes($0.cleanableBytes) : nil }
        case .trash: trash.result.flatMap { $0.isReadable && $0.total.allocatedBytes > 0 ? Format.bytes($0.total.allocatedBytes) : nil }
        case .largeFiles: largeFiles.result.flatMap { $0.files.isEmpty ? nil : Format.bytes($0.totalBytes) }
        case .duplicates: duplicates.result.flatMap { $0.reclaimableBytes > 0 ? Format.bytes($0.reclaimableBytes) : nil }
        default: nil
        }
    }
}
