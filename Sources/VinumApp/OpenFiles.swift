import AppKit
import SwiftUI
import VinumCore

/// Receives files opened from Finder ("Open With > Vinum", or dropped on the Dock icon).
///
/// Open events can arrive before SwiftUI has built the window and `AppModel` has its settings
/// (on a cold launch they come first), so they wait in `OpenQueue` until the model is ready.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter { $0.isFileURL && ["exe", "msi"].contains($0.pathExtension.lowercased()) }
        guard !files.isEmpty else { return }
        MainActor.assumeIsolated {
            OpenQueue.shared.add(files)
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
