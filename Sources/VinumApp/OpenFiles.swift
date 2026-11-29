import AppKit
import SwiftUI
import VinumCore

/// Receives files opened from Finder ("Open With > Vinum", or dropped on the Dock icon).
///
/// Open events can arrive before SwiftUI has built the window and `AppModel` has its settings
/// (on a cold launch they come first), so they wait in `OpenQueue` until the model is ready.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by VinumApp once the model exists, so quitting can check for work in progress.
    weak var model: AppModel?

    /// A Dock click (or `open`) with the window closed brings it back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainActor.assumeIsolated { showMainWindow() }
        }
        return true
    }

    /// Shows the main window: the existing one, or a fresh one through SwiftUI's own
    /// Window > Vinum command (the scene's `openWindow(id: "main")`).
    @MainActor
    func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let windowMenu = NSApp.windowsMenu ?? NSApp.mainMenu?.item(withTitle: "Window")?.submenu
        if let item = windowMenu?.items.first(where: { $0.title == "Vinum" }), let action = item.action {
            NSApp.sendAction(action, to: item.target, from: item)
        }
    }

    /// Closing the window never quits Vinum by itself: downloads, installs and run tracking go on,
    /// and the Dock icon or a file from Finder brings the window back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Asks before a quit (Cmd-Q, logout, or another app's quit event, e.g. a utility that quits
    /// apps without windows) would cut off a download, helper install or bottle setup.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard let work = model?.workInProgress else { return .terminateNow }
            let alert = NSAlert()
            alert.messageText = "Quit Vinum while \(work)?"
            alert.informativeText = "Quitting stops it now. You can start it again later."
            alert.addButton(withTitle: "Keep Running")
            alert.addButton(withTitle: "Quit Anyway")
            NSApp.activate(ignoringOtherApps: true)
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter { $0.isFileURL && ["exe", "msi"].contains($0.pathExtension.lowercased()) }
        guard !files.isEmpty else { return }
        MainActor.assumeIsolated {
            OpenQueue.shared.add(files)
            // The Open sheet needs the window, which may be closed.
            showMainWindow()
        }
    }
}

/// Files waiting to be opened, handed to the model once it is ready.
@MainActor
final class OpenQueue {
    static let shared = OpenQueue()

    private var pending: [URL] = []
    private var handler: (([URL]) -> Void)?

    func add(_ urls: [URL]) {
        if let handler {
            handler(urls)
        } else {
            pending += urls
        }
    }

    /// Called once the model is ready; delivers anything that arrived earlier.
    func attach(_ handler: @escaping ([URL]) -> Void) {
        self.handler = handler
        if !pending.isEmpty {
            let urls = pending
            pending = []
            handler(urls)
        }
    }
}

/// Asks which bottle to run a file from Finder in.
struct OpenWithSheet: View {
    @EnvironmentObject private var model: AppModel
    let request: AppModel.OpenRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: model.icon(forProgram: request.file))
                    .resizable()
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open \u{201C}\(request.file.lastPathComponent)\u{201D}")
                        .font(.headline)
                    Text(request.file.deletingLastPathComponent().path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if model.bottles.isEmpty {
                Text("There are no bottles yet. Make one first, then open the file again.")
                    .foregroundStyle(.secondary)
            } else {
                Picker("Bottle", selection: $model.openBottleID) {
                    ForEach(model.bottles) { bottle in
                        Text("\(bottle.name)  (\(bottle.backend.shortName))").tag(Optional(bottle.id))
                    }
                }
                if let note = request.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                if model.bottles.isEmpty {
                    Button("New bottle…") {
                        model.cancelOpen()
                        model.openNewBottleSheet()
                    }
                }
                Spacer()
                Button("Cancel", role: .cancel) {
                    model.cancelOpen()
                }
                .keyboardShortcut(.cancelAction)
                Button("Run") {
                    model.confirmOpen()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.openBottleID == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

extension AppModel {
    /// The icon for a Windows program: its own icon when it has one, else the Finder icon.
    func icon(forProgram file: URL) -> NSImage {
        ProgramIcons.shared.icon(for: file)
    }
}

/// Program icons read from .exe resources, cached per path and modification date.
@MainActor
final class ProgramIcons {
    static let shared = ProgramIcons()
    private var cache: [String: NSImage] = [:]

    func icon(for file: URL) -> NSImage {
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = "\(file.path)|\(modified?.timeIntervalSince1970 ?? 0)"
        if let cached = cache[key] { return cached }
        let image: NSImage
        if let cgImage = PEIcon.largestImage(fromExecutable: file) {
            image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        } else {
            image = NSWorkspace.shared.icon(forFile: file.path)
        }
        cache[key] = image
        return image
    }
}

extension AppModel {
    /// Makes `~/Applications/Vinum/<program>.app`, which starts the program in this bottle with
    /// the same arguments, and shows it in Finder.
    func createShortcut(for program: RecentProgram, in bottle: Bottle) {
        // Vinum.app bundles the CLI in Contents/Helpers. A `swift run` build has it next to the app binary.
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/vinum")
        let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("vinum")
        guard let cli = [bundled, sibling].compactMap({ $0 }).first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) else {
            errorMessage = "Shortcuts need the vinum command-line tool inside Vinum.app. Rebuild the app with scripts/make-app.sh."
            return
        }
        do {
            let app = try ShortcutMaker.create(
                name: ShortcutMaker.name(for: program.exe),
                spec: ShortcutSpec(bottle: bottle.name, exe: program.exe.path, arguments: program.arguments),
                cli: cli,
                fallbackIcon: Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
            NSWorkspace.shared.activateFileViewerSelecting([app])
        } catch {
            errorMessage = "Could not create the shortcut: \(error)"
        }
    }
}

