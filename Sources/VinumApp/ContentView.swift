import SwiftUI
import VinumCore

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if !model.rosettaInstalled {
                RosettaBanner()
            }
            if let message = model.errorMessage {
                ErrorBanner(message: message)
            }
            NavigationSplitView {
                List(selection: $model.selectedID) {
                    ForEach(model.bottles) { bottle in
                        Label(bottle.name, systemImage: "wineglass")
                            .tag(bottle.id)
                    }
                }
                .navigationTitle("Bottles")
                .navigationSplitViewColumnWidth(min: 180, ideal: 220)
            } detail: {
                if let bottle = model.selectedBottle {
                    BottleDetailView(bottle: bottle)
                } else {
                    Text(model.bottles.isEmpty ? "No bottles yet. Click New bottle to create one." : "Select a bottle.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        }
        .sheet(isPresented: $model.showingNewBottle) {
            NewBottleSheet()
        }
        .sheet(isPresented: $model.showingRuntimes) {
            RuntimesSheet()
        }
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
