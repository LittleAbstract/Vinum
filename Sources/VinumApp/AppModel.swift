import Foundation
import VinumCore

/// All app state: the bottle list, the selection, the Wine runtime and the error banner.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var bottles: [Bottle] = []
    @Published var selectedID: Bottle.ID? {
        didSet {
            // Remember the selection by name, so the app reopens on the same bottle.
            UserDefaults.standard.set(selectedBottle?.name, forKey: "vinum.selectedBottle")
        }
    }
    @Published var errorMessage: String?
    @Published private(set) var rosettaInstalled = true
    @Published private(set) var isInstallingRosetta = false
    @Published private(set) var rosettaPhaseOutNotice: String?
    @Published var rosettaPhaseOutDismissed = false
    @Published private(set) var wineBinary: URL?
    @Published private(set) var initializingBottleID: Bottle.ID?

    // Presentation state for the New bottle sheet and the delete confirmation.
    @Published var showingNewBottle = false
    @Published var newBottleName = ""
    @Published var newBottleBackend: Bottle.Backend = .dxvk
    @Published var confirmingDelete = false

    private let store = BottleStore(root: BottleStore.defaultRoot)
    private let runtime = RuntimeManager(root: RuntimeManager.defaultRoot)
    private var runningProcesses: [Process] = []

    init() {
        // Read before refresh(): reloading clears an empty selection, which overwrites the saved name.
        let saved = UserDefaults.standard.string(forKey: "vinum.selectedBottle")
        refresh()
        if let name = saved {
            selectedID = bottles.first { $0.name == name }?.id
        }
        startRunPolling()
    }

    var selectedBottle: Bottle? {
        bottles.first { $0.id == selectedID }
    }

    /// Re-checks Rosetta, the Wine runtime and the bottle list.
    func refresh() {
        rosettaInstalled = RosettaCheck.isInstalled()
        rosettaPhaseOutNotice = RosettaCheck.phaseOutNotice
        _ = resolveWine()
        reloadBottles()
    }

    func reloadBottles() {
        do {
            bottles = try store.list()
            if selectedBottle == nil { selectedID = nil }
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// App-wide settings (new-bottle defaults, log level, sync). Set by VinumApp at launch.
    var settings: AppSettings?

    /// A launcher that applies the app-wide settings (log level, esync/msync) to every run.
    private func launcher(_ wine: URL) -> WineLauncher {
        var launcher = WineLauncher(wineBinary: wine)
        launcher.extraEnvironment = settings?.launchEnvironment ?? [:]
        return launcher
    }

    func openNewBottleSheet() {
        newBottleName = ""
        newBottleBackend = settings?.defaultBackend ?? .dxvk
        showingNewBottle = true
    }

    /// Creates a bottle from the sheet's fields and closes the sheet on success.
    func submitNewBottle() {
        if createBottle(name: newBottleName, backend: newBottleBackend) != nil {
            showingNewBottle = false
        }
    }

    /// Creates a bottle and selects it. Returns nil and sets `errorMessage` on failure.
    @discardableResult
    func createBottle(name: String, backend: Bottle.Backend) -> Bottle? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Give the bottle a name."
            return nil
        }
        guard !trimmed.contains("/"), !trimmed.hasPrefix(".") else {
            errorMessage = "Bottle names cannot contain \"/\" or start with \".\"."
            return nil
        }
        guard !FileManager.default.fileExists(atPath: store.bottleFolder(named: trimmed).path) else {
            errorMessage = "A bottle named \"\(trimmed)\" already exists."
            return nil
        }
        do {
            var bottle = try store.create(
                name: trimmed, windowsVersion: settings?.defaultWindowsVersion ?? "win10", backend: backend)
            // The default runtime from Settings, if it is installed. D3DMetal always uses GPTK's Wine.
            if let runtimeID = settings?.defaultRuntime, backend == .wined3d || backend == .dxvk,
               installedRuntimes.contains(runtimeID) {
                bottle.runtime = runtimeID
                try store.save(bottle)
            }
            reloadBottles()
            selectedID = bottle.id
            if let wine = try? runtime.wineBinary(for: bottle) {
                initializePrefix(bottle, wine: wine)
            } else if backend == .dxmt {
                // Fetch the DXMT runtime, then set the prefix up on it.
                let id = bottle.id
                installDXMTRuntime {
                    if let fresh = self.bottles.first(where: { $0.id == id }),
                       let wine = try? self.runtime.wineBinary(for: fresh) {
                        self.initializePrefix(fresh, wine: wine)
                    }
                }
            }
            return bottle
        } catch {
            errorMessage = Self.message(for: error)
            return nil
        }
    }

    /// Runs `wineboot` for a new bottle in the background so its first launch works.
    /// `initializingBottleID` is set while this runs.
    private func initializePrefix(_ bottle: Bottle, wine: URL) {
        initializingBottleID = bottle.id
        let launcher = launcher(wine)
        Task {
            do {
                try await Task.detached {
                    try launcher.initializePrefix(bottle)
                }.value
            } catch {
                errorMessage = "Setting up the \"\(bottle.name)\" prefix failed: \(Self.message(for: error))"
            }
            if initializingBottleID == bottle.id { initializingBottleID = nil }
        }
    }

    /// Stops the bottle's Wine processes and deletes its folder.
    func deleteBottle(_ bottle: Bottle) {
        if let wine = try? runtime.wineBinary(for: bottle) {
            try? launcher(wine).shutdown(bottle)
        }
        confirmingDelete = false
        do {
            try store.delete(named: bottle.name)
            selectedID = nil
            reloadBottles()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// Runs a Windows executable in the bottle. Shows an error instead of crashing when Wine or Rosetta is missing.
    func run(executable: URL, arguments: [String] = [], in bottle: Bottle) {
        guard rosettaInstalled else {
            errorMessage = "Windows apps can't run because Rosetta 2 isn't available on this Mac."
            return
        }
        do {
            let wine = try runtime.wineBinary(for: bottle)
            let id = bottle.id
            let process = try launcher(wine).run(
                exe: executable, arguments: arguments, in: bottle, onOutput: { _ in },
                onExit: { _ in
                    Task { @MainActor in self.processExited(in: id) }
                })
            runningProcesses.removeAll { !$0.isRunning }
            runningProcesses.append(process)
            runningCounts[id, default: 0] += 1
            logsVersion += 1
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    // MARK: Helpers

    /// The helper being installed, and how far it is. nil when idle (one install at a time).
    struct HelperProgress {
        let bottleID: Bottle.ID
        let helperID: String
        var stage: HelperInstaller.Stage
    }

    @Published private(set) var helperProgress: HelperProgress?

    /// Downloads, verifies and installs a helper into the bottle in the background, then records it.
    func installHelper(_ entry: HelperCatalogEntry, in bottle: Bottle) {
        guard helperProgress == nil else { return }
        guard rosettaInstalled else {
            errorMessage = "Windows installers can't run because Rosetta 2 isn't available on this Mac."
            return
        }
        let wine: URL
        do {
            wine = try runtime.wineBinary(for: bottle)
        } catch {
            errorMessage = Self.message(for: error)
            return
        }
        helperProgress = HelperProgress(bottleID: bottle.id, helperID: entry.id, stage: .downloading(entry.id, fraction: nil))
        let installer = HelperInstaller(launcher: launcher(wine))
        Task {
            do {
                try await installer.install(entry, into: bottle) { stage in
                    Task { @MainActor in self.helperProgress?.stage = stage }
                }
                // Re-read the bottle: its settings may have changed while the helper installed.
                var fresh = (try? store.load(named: bottle.name)) ?? bottle
                fresh.installedHelpers = Array(Set((fresh.installedHelpers ?? []) + [entry.id])).sorted()
                try store.save(fresh)
                reloadBottles()
            } catch {
                errorMessage = "Installing \(entry.title) into \"\(bottle.name)\" failed: \(Self.message(for: error))"
            }
            helperProgress = nil
        }
    }

    /// What Vinum is busy with that quitting would stop, in words for a sentence, or nil.
    var workInProgress: String? {
        if let progress = helperProgress {
            return "installing \(HelperCatalog.entry(id: progress.helperID)?.title ?? progress.helperID)"
        }
        if let stage = runtimeInstallStage {
            switch stage {
            case .downloading(let id, _), .verifying(let id), .extracting(let id):
                return "installing \(RuntimeCatalog.entry(id: id)?.title ?? id)"
            }
        }
        if let id = initializingBottleID, let bottle = bottles.first(where: { $0.id == id }) {
            return "setting up the \u{201C}\(bottle.name)\u{201D} bottle"
        }
        return nil
    }

    // MARK: Files opened from Finder

    /// A file from Finder waiting for the user to pick a bottle.
    struct OpenRequest: Identifiable {
        let id = UUID()
        let file: URL
        /// Why the preselected bottle was chosen, shown under the picker.
        let note: String?
    }

    @Published var openRequest: OpenRequest?
    /// The bottle chosen in the Open sheet.
    @Published var openBottleID: Bottle.ID?
    private var openBacklog: [URL] = []

    /// Queues files from Finder and asks about the first one.
    func requestOpen(_ files: [URL]) {
        openBacklog += files
        showNextOpen()
    }

    private func showNextOpen() {
        guard openRequest == nil, !openBacklog.isEmpty else { return }
        let file = openBacklog.removeFirst()
        if let last = lastBottle(thatRan: file) {
            openBottleID = last.id
            openRequest = OpenRequest(file: file, note: "\(last.name) ran this file before.")
        } else {
            openBottleID = selectedID ?? bottles.first?.id
            openRequest = OpenRequest(file: file, note: nil)
        }
    }

    /// The bottle that ran this exact file most recently, from the bottles' run logs.
    func lastBottle(thatRan file: URL) -> Bottle? {
        let path = file.standardizedFileURL.path
        var best: (bottle: Bottle, date: Date)?
        for bottle in bottles {
            guard let program = RecentProgram.list(for: bottle, limit: 50)
                    .first(where: { $0.exe.standardizedFileURL.path == path }) else { continue }
            if best == nil || program.lastRun > best!.date { best = (bottle, program.lastRun) }
        }
        return best?.bottle
    }

    func confirmOpen() {
        guard let request = openRequest, let bottle = bottles.first(where: { $0.id == openBottleID }) else { return }
        openRequest = nil
        selectedID = bottle.id
        run(executable: request.file, in: bottle)
        showNextOpen()
    }

    func cancelOpen() {
        openRequest = nil
        showNextOpen()
    }

    // MARK: Log viewer

    /// Which bottle's logs the log viewer sheet shows, and which run to open on.
    struct LogViewerRequest: Identifiable {
        let id = UUID()
        let bottle: Bottle
        let logID: RunLog.ID?
    }

    @Published var logViewer: LogViewerRequest?

    func showLogs(for bottle: Bottle, program: RecentProgram? = nil) {
        let log = program.flatMap { RunLog.latest(for: $0.exe, in: bottle) }
        logViewer = LogViewerRequest(bottle: bottle, logID: log?.id)
    }

    // MARK: Running programs

    /// Programs this app session started that are still running, per bottle. Gives instant
    /// feedback; `liveRuns` catches up on the next poll.
    @Published private(set) var runningCounts: [Bottle.ID: Int] = [:]
    /// Runs still going according to their logs' pid and start time, per bottle. This also sees
    /// runs started from the CLI or before the app was relaunched.
    @Published private(set) var liveRuns: [Bottle.ID: [RunLog]] = [:]
    /// Bottles whose wineserver is up without a live Vinum run (e.g. Wine started by hand, or
    /// the few seconds the server lingers after the last program exits).
    @Published private(set) var wineActive: Set<Bottle.ID> = []
    /// Bumped when a run starts or ends, so views re-read the recent-programs list.
    @Published private(set) var logsVersion = 0

    func isRunning(_ bottle: Bottle) -> Bool {
        (runningCounts[bottle.id] ?? 0) > 0 || !(liveRuns[bottle.id] ?? []).isEmpty
    }

    func isWineActive(_ bottle: Bottle) -> Bool {
        wineActive.contains(bottle.id)
    }

    private var pollTimer: Timer?
    private var isPolling = false

    /// Re-checks run state every 2 seconds, off the main thread.
    private func startRunPolling() {
        pollRuns()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollRuns() }
        }
    }

    private func pollRuns() {
        guard !isPolling else { return }
        isPolling = true
        let bottles = self.bottles
        Task {
            let (live, active) = await Task.detached { () -> ([Bottle.ID: [RunLog]], Set<Bottle.ID>) in
                var live: [Bottle.ID: [RunLog]] = [:]
                var active = Set<Bottle.ID>()
                for bottle in bottles {
                    let runs = RunLog.live(in: bottle)
                    if !runs.isEmpty {
                        live[bottle.id] = runs
                    } else if WineServerProbe.isRunning(prefix: bottle.prefixPath) {
                        active.insert(bottle.id)
                    }
                }
                return (live, active)
            }.value
            if live != liveRuns {
                liveRuns = live
                logsVersion += 1
            }
            if active != wineActive { wineActive = active }
            isPolling = false
        }
    }

    private func processExited(in id: Bottle.ID) {
        let remaining = (runningCounts[id] ?? 1) - 1
        runningCounts[id] = remaining > 0 ? remaining : nil
        logsVersion += 1
    }

    /// Ends every Windows process in the bottle (wineserver -k), off the main thread.
    func stop(_ bottle: Bottle) {
        guard let wine = try? runtime.wineBinary(for: bottle) else { return }
        let launcher = launcher(wine)
        Task.detached {
            try? launcher.shutdown(bottle)
        }
    }

    func recentPrograms(for bottle: Bottle) -> [RecentProgram] {
        _ = logsVersion
        return RecentProgram.list(for: bottle)
    }

    // MARK: Display names

    /// A readable name for a runtime folder: the catalog title when Vinum knows it.
    func runtimeTitle(_ id: String) -> String {
        RuntimeCatalog.entry(id: id)?.title ?? id
    }

    /// What a bottle actually runs on, including what "Default" resolves to.
    func runtimeTitle(for bottle: Bottle, short: Bool = false) -> String {
        func title(_ id: String) -> String {
            guard let entry = RuntimeCatalog.entry(id: id) else { return id }
            return short ? entry.shortTitle : entry.title
        }
        if let id = bottle.runtime { return title(id) }
        if bottle.backend == .d3dMetal { return short ? "GPTK" : "Game Porting Toolkit Wine" }
        if bottle.backend == .dxmt { return title(RuntimeManager.dxmtRuntimeID) }
        guard let wine = try? runtime.activeWineBinary(),
              let id = installedRuntimes.first(where: { wine.path.contains("/Runtimes/\($0)/") }) else {
            return "No runtime installed"
        }
        return title(id)
    }

    /// Installs Rosetta 2 off the main thread. Needs an administrator.
    func installRosetta() async {
        isInstallingRosetta = true
        defer { isInstallingRosetta = false }
        do {
            try await Task.detached { try RosettaCheck.install() }.value
        } catch {
            errorMessage = Self.message(for: error)
        }
        rosettaInstalled = RosettaCheck.isInstalled()
    }

    func dismissError() {
        errorMessage = nil
    }

    /// Folder with DXVK's x64/ and x32/ DLLs: the one chosen in Settings, else the downloaded
    /// catalog DXVK. Setting it stores (or with nil, clears) the user's choice in UserDefaults.
    var dxvkFolder: URL? {
        get { dxvkChoice ?? RuntimeInstaller(runtimes: runtime).installedDXVK() }
        set { UserDefaults.standard.set(newValue, forKey: Self.dxvkKey) }
    }

    /// The DXVK folder the user chose by hand, if any.
    var dxvkChoice: URL? { UserDefaults.standard.url(forKey: Self.dxvkKey) }

    private static let dxvkKey = "vinum.dxvkFolder"

    /// Runtime folder names under Runtimes/, for the runtime picker.
    var installedRuntimes: [String] { runtime.installedRuntimes() }

    // MARK: Runtime downloads

    @Published var showingRuntimes = false
    /// What the running install is doing, shown in the Runtimes sheet. nil when idle.
    @Published private(set) var runtimeInstallStage: RuntimeInstaller.Stage?
    /// Bumped after an install so views re-read `installedRuntimes`.
    @Published private(set) var runtimesVersion = 0

    var isInstallingRuntime: Bool { runtimeInstallStage != nil }

    func isRuntimeInstalled(_ entry: RuntimeCatalogEntry) -> Bool {
        RuntimeInstaller(runtimes: runtime).isInstalled(entry)
    }

    /// Downloads, verifies and installs a catalog runtime (and its requirement) in the background.
    func installRuntime(_ entry: RuntimeCatalogEntry, then completion: (() -> Void)? = nil) {
        guard !isInstallingRuntime else { return }
        runtimeInstallStage = .downloading(entry.id, fraction: nil)
        let installer = RuntimeInstaller(runtimes: runtime)
        Task {
            do {
                try await installer.install(entry) { stage in
                    Task { @MainActor in
                        if self.runtimeInstallStage != nil { self.runtimeInstallStage = stage }
                    }
                }
            } catch {
                errorMessage = Self.message(for: error)
            }
            runtimeInstallStage = nil
            runtimesVersion += 1
            refresh()
            if installer.isInstalled(entry) { completion?() }
        }
    }

    /// Installs the DXMT runtime (and what it needs), showing progress in the runtimes sheet.
    private func installDXMTRuntime(then completion: @escaping () -> Void) {
        guard let entry = RuntimeCatalog.entry(id: RuntimeManager.dxmtRuntimeID) else { return }
        showingRuntimes = true
        installRuntime(entry, then: completion)
    }

    /// Pins a bottle to a runtime (nil = default rule), saves it, and re-runs prefix setup,
    /// since a prefix must be updated whenever the Wine version under it changes.
    func setRuntime(_ name: String?, for bottle: Bottle) {
        var updated = bottle
        updated.runtime = name
        do {
            let wine = try runtime.wineBinary(for: updated)
            try store.save(updated)
            reloadBottles()
            initializePrefix(updated, wine: wine)
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// Switches a bottle's graphics backend: copies the DLLs into the prefix and saves the choice.
    func setBackend(_ backend: Bottle.Backend, for bottle: Bottle) {
        // DXMT needs its own runtime. If it is missing, download it first, then switch.
        if backend == .dxmt, bottle.runtime == nil,
           runtime.wineBinary(inRuntime: RuntimeManager.dxmtRuntimeID) == nil {
            let id = bottle.id
            installDXMTRuntime {
                if let fresh = self.bottles.first(where: { $0.id == id }) {
                    self.setBackend(.dxmt, for: fresh)
                }
            }
            return
        }
        // DXVK needs its DLLs. With no folder chosen and none downloaded, fetch the catalog DXVK.
        if backend == .dxvk, dxvkFolder == nil, let entry = RuntimeCatalog.entry(id: RuntimeCatalog.dxvkID) {
            let id = bottle.id
            showingRuntimes = true
            installRuntime(entry) {
                if let fresh = self.bottles.first(where: { $0.id == id }) {
                    self.setBackend(.dxvk, for: fresh)
                }
            }
            return
        }
        do {
            // The runtime this bottle will use with the new backend provides the builtin DLLs
            // the installer restores.
            var candidate = bottle
            candidate.backend = backend
            // A DXMT runtime pinned for DXMT would keep DXMT active under any other backend.
            if backend != .dxmt, let pinned = bottle.runtime, runtime.hasDXMT(runtime: pinned) {
                candidate.runtime = nil
            }
            let oldWine = try? runtime.wineBinary(for: bottle)
            let wine = try runtime.wineBinary(for: candidate)
            let wineLib = wine.deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("lib/wine", isDirectory: true)
            let gptkDefault = RuntimeManager.gptkWineRoot.appendingPathComponent("lib/wine/x86_64-windows", isDirectory: true)
            try GraphicsBackendInstaller.apply(
                backend,
                to: bottle,
                dxvkRoot: dxvkFolder,
                d3dMetalRoot: gptkDefault,
                wineLibRoot: wineLib
            )
            let updated = candidate
            try store.save(updated)
            reloadBottles()
            // A different Wine underneath (e.g. GPTK or the DXMT runtime) needs the prefix updated.
            if oldWine != wine {
                initializePrefix(updated, wine: wine)
            }
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @discardableResult
    private func resolveWine() -> URL? {
        do {
            wineBinary = try runtime.activeWineBinary()
        } catch {
            wineBinary = nil
            errorMessage = Self.message(for: error)
        }
        return wineBinary
    }

    private static func message(for error: Error) -> String {
        if let vinumError = error as? VinumError { return vinumError.description }
        return error.localizedDescription
    }
}
