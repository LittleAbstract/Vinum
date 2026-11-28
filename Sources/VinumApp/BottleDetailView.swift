import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VinumCore

struct BottleDetailView: View {
    @EnvironmentObject private var model: AppModel
    let bottle: Bottle

    var body: some View {
        Form {
            if model.initializingBottleID == bottle.id {
                Section {
                    Label("Setting up the Windows prefix. This takes a few minutes the first time.", systemImage: "hourglass")
                }
            }

            Section {
                LabeledContent("Name", value: bottle.name)
                Picker("Graphics backend", selection: Binding(
                    get: { bottle.backend },
                    set: { model.setBackend($0, for: bottle) }
                )) {
                    ForEach(Bottle.Backend.allCases, id: \.self) { backend in
                        Text(backend.displayName).tag(backend)
                    }
                }
                .disabled(model.initializingBottleID == bottle.id)
                Picker("Wine runtime", selection: Binding(
                    get: { bottle.runtime ?? "" },
                    set: { model.setRuntime($0.isEmpty ? nil : $0, for: bottle) }
                )) {
                    Text("Default").tag("")
                    ForEach(model.installedRuntimes, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .disabled(model.initializingBottleID == bottle.id)
                if bottle.backend == .dxvk {
                    folderRow(
                        title: "DXVK folder",
                        path: model.dxvkFolder,
                        choose: { model.dxvkFolder = pickFolder(title: "Choose the DXVK folder (contains x64 and x32)") }
                    )
                }
                if bottle.backend == .d3dMetal {
                    LabeledContent("D3DMetal") {
                        Text(gptkInstalled
                             ? "Ready (Game Porting Toolkit)"
                             : "Not installed: brew install --cask gcenx/wine/game-porting-toolkit")
                            .foregroundStyle(gptkInstalled ? .primary : .secondary)
                            .textSelection(.enabled)
                    }
                }
                LabeledContent("Windows version", value: bottle.windowsVersion)
                LabeledContent("Prefix path") {
                    Text(bottle.prefixPath.path)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }

            Section {
                HStack {
                    Button("Run .exe…") {
                        runExecutable()
                    }
                    .disabled(model.initializingBottleID == bottle.id)
                    Spacer()
                    Button("Delete bottle", role: .destructive) {
                        model.confirmingDelete = true
                    }
                }
                Button("Show run logs") {
                    showLogs()
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .navigationTitle(bottle.name)
        .confirmationDialog(
            "Delete \"\(bottle.name)\"?",
            isPresented: $model.confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                model.deleteBottle(bottle)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the bottle and its prefix folder. It cannot be undone.")
        }
    }

    private var gptkInstalled: Bool {
        FileManager.default.isExecutableFile(
            atPath: RuntimeManager.gptkWineRoot.appendingPathComponent("bin/wine64").path)
    }

    /// Opens the bottle's logs folder in Finder, creating it if no run has happened yet.
    private func showLogs() {
        let folder = WineLauncher.logsFolder(for: bottle)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private func folderRow(title: String, path: URL?, choose: @escaping () -> Void) -> some View {
        LabeledContent(title) {
            HStack {
                Text(path?.lastPathComponent ?? "Not set")
                    .foregroundStyle(path == nil ? .secondary : .primary)
                Button("Choose…", action: choose)
            }
        }
    }

    private func pickFolder(title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func runExecutable() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Windows program"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["exe", "msi"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.run(executable: url, in: bottle)
    }
}

extension Bottle.Backend {
    var displayName: String {
        switch self {
        case .wined3d: return "WineD3D (OpenGL)"
        case .dxvk: return "DXVK (MoltenVK)"
        case .d3dMetal: return "D3DMetal (Game Porting Toolkit)"
        }
    }
}
