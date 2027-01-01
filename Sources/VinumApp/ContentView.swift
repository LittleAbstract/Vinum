import SwiftUI
import VinumCore

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        // The split view is the window's root, so the toolbar stays unified with the sidebar.
        // Banners sit inside the detail column instead of above the whole split view.
        NavigationSplitView {
            List(selection: $model.selectedID) {
                Section("Bottles") {
                    ForEach(model.bottles) { bottle in
                        BottleRow(bottle: bottle)
                            .tag(bottle.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            Group {
                if let bottle = model.selectedBottle {
                    // A fresh view per bottle, so Run, drop and sheet actions never act on the
                    // previously selected bottle.
                    BottleDetailView(bottle: bottle)
                        .id(bottle.id)
                } else {
                    EmptyDetail()
                }
            }
            // No separate title-bar band over the detail column: it overhung the sidebar
            // divider by a couple of points and clashed with the page colour below it.
            .toolbarBackground(.hidden, for: .windowToolbar)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if !model.rosettaInstalled {
                        RosettaBanner()
                    } else if let notice = model.rosettaPhaseOutNotice, !model.rosettaPhaseOutDismissed {
                        RosettaPhaseOutBanner(message: notice)
                    }
                    if let message = model.errorMessage {
                        ErrorBanner(message: message)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.showingRuntimes = true
                } label: {
                    Label("Wine runtimes", systemImage: "arrow.down.circle")
                }
                .help("Download Wine runtimes")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.openNewBottleSheet()
                } label: {
                    Label("New bottle", systemImage: "plus")
                }
                .help("New bottle")
            }
        }
        .sheet(isPresented: $model.showingNewBottle) {
            NewBottleSheet()
        }
        .sheet(isPresented: $model.showingRuntimes) {
            RuntimesSheet()
        }
        .sheet(item: $model.logViewer) { request in
            LogViewerSheet(bottle: request.bottle, selecting: request.logID)
        }
        .sheet(item: $model.openRequest) { request in
            OpenWithSheet(request: request)
        }
    }
}

private struct BottleRow: View {
    @EnvironmentObject private var model: AppModel
    let bottle: Bottle

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wineglass.fill")
                .foregroundStyle(bottle.backend.tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(bottle.name)
                    .lineLimit(1)
                Text("\(bottle.backend.shortName), \(model.runtimeTitle(for: bottle, short: true))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.isRunning(bottle) {
                Circle()
                    .fill(.green)
                    .frame(width: 7, height: 7)
                    .help("A program is running")
            }
        }
        .padding(.vertical, 2)
    }
}

/// Shown when no bottle is selected. With no bottles at all, it explains what one is.
private struct EmptyDetail: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            if model.bottles.isEmpty {
                Text("Make your first bottle")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                Text("A bottle is a separate Windows setup. Give each game or app its own, so their settings never clash.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 340)
                Button("New bottle") {
                    model.openNewBottleSheet()
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.claret)
                .controlSize(.large)
            } else {
                Text("Choose a bottle to run a program in it.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RosettaBanner: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text("Rosetta 2 is not installed. Windows apps need it on Apple Silicon.")
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(model.isInstallingRosetta ? "Installing…" : "Install Rosetta") {
                Task { await model.installRosetta() }
            }
            .disabled(model.isInstallingRosetta)
        }
        .padding(10)
        .background(Color.yellow.opacity(0.25))
    }
}

/// Warns that Apple is phasing out Rosetta, which every Wine runtime depends on. Dismissable for the session.
private struct RosettaPhaseOutBanner: View {
    @EnvironmentObject private var model: AppModel
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
            Text(message)
                .frame(maxWidth: .infinity, alignment: .leading)
            Link("Details", destination: URL(string: "https://developer.apple.com/news/?id=w5ngl9k2")!)
            Button("Dismiss") { model.rosettaPhaseOutDismissed = true }
        }
        .padding(10)
        .background(Color.orange.opacity(0.2))
    }
}

struct ErrorBanner: View {
    @EnvironmentObject private var model: AppModel
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
            Text(message)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                model.dismissError()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Dismiss")
        }
        .padding(10)
        .background(Color.red.opacity(0.15))
    }
}
