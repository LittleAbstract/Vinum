import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VinumCore

struct BottleDetailView: View {
    @EnvironmentObject private var model: AppModel
    let bottle: Bottle

    private var isSettingUp: Bool {
        model.initializingBottleID == bottle.id || model.helperProgress?.bottleID == bottle.id
    }
    private var isRunning: Bool { model.isRunning(bottle) }

    var body: some View {
        VStack(spacing: 0) {
            BottleLabel(
                name: bottle.name,
                runtime: model.runtimeTitle(for: bottle),
                graphics: "\(bottle.backend.displayName) graphics"
            ) {
                labelActions
            }
            // Matches the grouped Form's section inset, so the label lines up with the sections.
            .padding(.horizontal, 47)
            .padding(.top, 20)

            Form {
                recentSection
                settingsSection
                helpersSection
                filesSection
            }
            .formStyle(.grouped)
        }
        .navigationTitle(bottle.name)
        .dropDestination(for: URL.self) { urls, _ in
            guard let exe = urls.first(where: { ["exe", "msi"].contains($0.pathExtension.lowercased()) }),
                  !isSettingUp else { return false }
            model.run(executable: exe, in: bottle)
            return true
        }
        .confirmationDialog(
            "Delete \"\(bottle.name)\"?",
            isPresented: $model.confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete bottle", role: .destructive) {
                model.deleteBottle(bottle)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the bottle's Windows drive and everything installed in it. It cannot be undone.")
        }
    }

    // MARK: Label

    @ViewBuilder
    private var labelActions: some View {
        HStack(spacing: 12) {
            Button {
                chooseAndRun()
            } label: {
                Label("Run program…", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.claret)
            .disabled(isSettingUp)

            if isRunning {
                Button("Stop all") {
                    model.stop(bottle)
                }
                .help("Quit every Windows program in this bottle")
                Label("Running", systemImage: "circle.fill")
                    .font(.callout)
                    .foregroundStyle(Palette.glass)
                    .imageScale(.small)
            } else if model.isWineActive(bottle) {
                Button("Stop all") {
                    model.stop(bottle)
                }
                .help("Wine is running in this bottle, but not a program Vinum started. Quit it all.")
                Label("Wine active", systemImage: "circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            } else if isSettingUp {
                ProgressView()
                    .controlSize(.small)
                Text("Setting up Windows. The first time takes a few minutes.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text("or drop an .exe here")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Sections

    private var recentSection: some View {
        Section("Recent programs") {
            let programs = model.recentPrograms(for: bottle)
            if programs.isEmpty {
                Text("Programs you run in this bottle show up here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(programs) { program in
                HStack(spacing: 10) {
                    Image(nsImage: model.icon(forProgram: program.exe))
                        .resizable()
                        .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(program.exe.deletingPathExtension().lastPathComponent)
                        Text(subtitle(for: program))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Run") {
                        model.run(executable: program.exe, arguments: program.arguments, in: bottle)
                    }
                    .disabled(isSettingUp)
                }
                .contextMenu {
                    Button("View last log") {
                        model.showLogs(for: bottle, program: program)
                    }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([program.exe])
                    }
                    Divider()
                    Button("Create shortcut") {
                        model.createShortcut(for: program, in: bottle)
                    }
                    .help("Make an app in ~/Applications/Vinum that starts this program in this bottle")
                }
            }
        }
    }

    private var settingsSection: some View {
        Section("Settings") {
            Picker("Graphics", selection: Binding(
                get: { bottle.backend },
                set: { model.setBackend($0, for: bottle) }
            )) {
                ForEach(Bottle.Backend.allCases, id: \.self) { backend in
                    Text(backend.displayName).tag(backend)
                }
            }
            .disabled(isSettingUp || isRunning)

            Picker("Wine runtime", selection: Binding(
                get: { bottle.runtime ?? "" },
                set: { model.setRuntime($0.isEmpty ? nil : $0, for: bottle) }
            )) {
                Text("Default").tag("")
                ForEach(model.installedRuntimes, id: \.self) { id in
                    Text(model.runtimeTitle(id)).tag(id)
                }
            }
            .disabled(isSettingUp || isRunning)

            if bottle.backend == .dxvk {
                LabeledContent("DXVK folder") {
                    HStack {
                        Text(model.dxvkChoice?.lastPathComponent
                             ?? (model.dxvkFolder == nil ? "Downloaded when needed" : "Downloaded DXVK 1.10.3"))
                            .foregroundStyle(model.dxvkChoice == nil ? .secondary : .primary)
                        Button("Choose…") {
                            // Cancelling the panel keeps the current folder.
                            if let folder = pickFolder(title: "Choose the DXVK folder (it contains x64 and x32)") {
                                model.objectWillChange.send()
                                model.dxvkFolder = folder
                            }
                        }
                    }
                }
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
            LabeledContent("Windows version", value: windowsVersionName)
        }
    }

    /// Winetricks-style components to install into this bottle's prefix.
    private var helpersSection: some View {
        Section {
            ForEach(HelperCatalog.entries) { entry in
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title)
                        Text(entry.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let status = helperStatus(entry) {
                            Text(status)
                                .font(.caption)
                                .monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if bottle.installedHelpers?.contains(entry.id) == true {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else if model.helperProgress?.bottleID == bottle.id, model.helperProgress?.helperID == entry.id {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Install (\(max(entry.size / 1_000_000, 1)) MB)") {
                            model.installHelper(entry, in: bottle)
                        }
                        .disabled(model.helperProgress != nil || isSettingUp || isRunning)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Helpers")
        } footer: {
            Text("Downloaded when you install them (the same sources winetricks uses), checked against pinned checksums, and installed into this bottle only.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func helperStatus(_ entry: HelperCatalogEntry) -> String? {
        guard let progress = model.helperProgress, progress.bottleID == bottle.id, progress.helperID == entry.id else {
            return nil
        }
        switch progress.stage {
        case .downloading(_, let fraction?): return "Downloading… \(Int(fraction * 100))%"
        case .downloading: return "Downloading…"
        case .verifying: return "Verifying checksum…"
        case .installing: return "Installing… this can take a minute."
        }
    }

    private var filesSection: some View {
        Section("Files") {
            LabeledContent("Windows drive") {
                Button("Show C: drive") {
                    NSWorkspace.shared.open(bottle.prefixPath.appendingPathComponent("drive_c", isDirectory: true))
                }
            }
            LabeledContent("Run logs") {
                Button("View logs") {
                    model.showLogs(for: bottle)
                }
            }
            HStack {
                Spacer()
                Button("Delete bottle…", role: .destructive) {
                    model.confirmingDelete = true
                }
                .disabled(isRunning)
            }
        }
    }

    // MARK: Helpers

    private func subtitle(for program: RecentProgram) -> String {
        let when = program.lastRun.formatted(.relative(presentation: .named))
        let args = program.arguments.isEmpty ? "" : "  \(program.arguments.joined(separator: " "))"
        return "Last run \(when)\(args)"
    }

    /// Wine's version codes (win10, win7, …) as people say them.
    private var windowsVersionName: String {
        let names = ["win11": "Windows 11", "win10": "Windows 10", "win81": "Windows 8.1",
                     "win8": "Windows 8", "win7": "Windows 7", "winxp": "Windows XP"]
        return names[bottle.windowsVersion] ?? bottle.windowsVersion
    }

    private var gptkInstalled: Bool {
        FileManager.default.isExecutableFile(
            atPath: RuntimeManager.gptkWineRoot.appendingPathComponent("bin/wine64").path)
    }

    private func pickFolder(title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func chooseAndRun() {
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
        case .dxmt: return "DXMT (Metal)"
        }
    }
}
