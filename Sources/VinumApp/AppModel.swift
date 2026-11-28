import Foundation
import VinumCore

/// All app state: the bottle list, the selection, the Wine runtime and the error banner.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var bottles: [Bottle] = []
    @Published var selectedID: Bottle.ID?
    @Published var errorMessage: String?
    @Published private(set) var rosettaInstalled = true
    @Published private(set) var isInstallingRosetta = false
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
        refresh()
    }

    var selectedBottle: Bottle? {
        bottles.first { $0.id == selectedID }
    }

    /// Re-checks Rosetta, the Wine runtime and the bottle list.
    func refresh() {
        rosettaInstalled = RosettaCheck.isInstalled()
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

    func openNewBottleSheet() {
        newBottleName = ""
        newBottleBackend = .dxvk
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
            let bottle = try store.create(name: trimmed, backend: backend)
            reloadBottles()
            selectedID = bottle.id
            if let wine = try? runtime.wineBinary(for: bottle) {
                initializePrefix(bottle, wine: wine)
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
        Task {
            do {
                try await Task.detached {
                    try WineLauncher(wineBinary: wine).initializePrefix(bottle)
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
            try? WineLauncher(wineBinary: wine).shutdown(bottle)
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
    func run(executable: URL, in bottle: Bottle) {
        guard rosettaInstalled else {
            errorMessage = "Rosetta 2 is not installed, so Windows apps cannot run. Install it first."
            return
        }
        do {
            let wine = try runtime.wineBinary(for: bottle)
            let process = try WineLauncher(wineBinary: wine).run(exe: executable, in: bottle)
            runningProcesses.removeAll { !$0.isRunning }
            runningProcesses.append(process)
        } catch {
            errorMessage = Self.message(for: error)
        }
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

    /// Folder with DXVK's x64/ and x32/ DLLs, chosen by the user. Kept per viewer in UserDefaults.
    var dxvkFolder: URL? {
        get { UserDefaults.standard.url(forKey: Self.dxvkKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.dxvkKey) }
    }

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
        installedRuntimes.contains(entry.id)
    }

    /// Downloads, verifies and installs a catalog runtime (and its requirement) in the background.
    func installRuntime(_ entry: RuntimeCatalogEntry) {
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
        }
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
        do {
            // The runtime this bottle will use with the new backend provides the builtin DLLs
            // the installer restores.
            var candidate = bottle
            candidate.backend = backend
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
            var updated = bottle
            updated.backend = backend
            try store.save(updated)
            reloadBottles()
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
