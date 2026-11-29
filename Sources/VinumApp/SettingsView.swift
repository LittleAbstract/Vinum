import SwiftUI
import AppKit
import VinumCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "gearshape") }
            newBottles.tabItem { Label("New bottles", systemImage: "plus.square.on.square") }
            graphics.tabItem { Label("Graphics & runtimes", systemImage: "cpu") }
            advanced.tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
        }
        .frame(width: 560, height: 420)
        .preferredColorScheme(settings.colorScheme)
        .onAppear { settings.applyAppearance() }
    }

    // MARK: General

    private var general: some View {
        Form {
            Section {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("About") {
                LabeledContent("Open-source licenses") {
                    LicensesCommand()
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: New bottles

    private var newBottles: some View {
        Form {
            Section {
                Picker("Graphics backend", selection: $settings.defaultBackend) {
                    ForEach(Bottle.Backend.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Picker("Wine runtime", selection: $settings.defaultRuntime) {
                    Text("Default").tag(String?.none)
                    ForEach(model.installedRuntimes, id: \.self) { id in
                        Text(model.runtimeTitle(id)).tag(String?.some(id))
                    }
                }
                Picker("Windows version", selection: $settings.defaultWindowsVersion) {
                    ForEach(AppSettings.windowsVersions, id: \.id) { Text($0.name).tag($0.id) }
                }
            } footer: {
                Text("These apply to bottles you create from now on.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Graphics & runtimes

    private var graphics: some View {
        VStack(spacing: 0) {
            Form {
                Section("DXVK") {
                    HStack {
                        Text("DXVK folder")
                        Spacer()
                        Text(model.dxvkChoice?.lastPathComponent
                             ?? (model.dxvkFolder == nil ? "Not set (downloaded when needed)" : "Downloaded DXVK 1.10.3"))
                            .foregroundStyle(.secondary)
                        Button("Choose…") { chooseDXVK() }
                        Button("Use downloaded") {
                            model.objectWillChange.send()
                            model.dxvkFolder = nil
                        }
                        .disabled(model.dxvkChoice == nil)
                    }
                }
                Section("D3DMetal") {
                    HStack {
                        Text("Game Porting Toolkit")
                        Spacer()
                        if gptkInstalled {
                            Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Text("Not installed").foregroundStyle(.secondary)
                        }
                    }
                    if !gptkInstalled {
                        Text("brew install --cask gcenx/wine/game-porting-toolkit")
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                Section("Downloads: Wine runtimes and DXVK") {
                    RuntimeRows()
                }
                .id(model.runtimesVersion)
            }
            .formStyle(.grouped)
        }
    }

    private var gptkInstalled: Bool {
        FileManager.default.isExecutableFile(
            atPath: RuntimeManager.gptkWineRoot.appendingPathComponent("bin/wine64").path)
    }

    private func chooseDXVK() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        panel.message = "Choose the DXVK folder that contains x64 and x32."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.objectWillChange.send()
        model.dxvkFolder = url
    }

    // MARK: Advanced

    private var advanced: some View {
        Form {
            Section {
                Picker("Log detail", selection: $settings.logLevel) {
                    ForEach(AppSettings.LogLevel.allCases) { Text($0.displayName).tag($0) }
                }
                Text(settings.logLevel.explanation)
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Use esync/msync", isOn: $settings.syncEnabled)
                Text("Faster thread synchronization for most games. Turn off if a program hangs or crashes at start. Applies to every bottle.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Folders") {
                HStack {
                    Button("Show bottles folder") { reveal(BottleStore.defaultRoot) }
                    Button("Show runtimes folder") { reveal(RuntimeManager.defaultRoot) }
                    Button("Show downloads folder") { reveal(RuntimeInstaller.defaultDownloads) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func reveal(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }
}
