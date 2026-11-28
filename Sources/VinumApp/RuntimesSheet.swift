import SwiftUI
import VinumCore

/// Lists the downloadable Wine runtimes with an Install button each.
struct RuntimesSheet: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Wine runtimes")
                .font(.headline)
            Text("Downloads are checked against their published SHA-256 before they are installed.")
                .font(.callout)
                .foregroundStyle(.secondary)

            RuntimeList()

            HStack {
                Spacer()
                Button("Done") {
                    model.showingRuntimes = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

}

/// The catalog rows in their own form, for the runtimes sheet.
struct RuntimeList: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            RuntimeRows()
        }
        .formStyle(.grouped)
        .id(model.runtimesVersion)
    }
}

/// The catalog rows with an Install button each, to place inside a Form (sheet and Settings).
struct RuntimeRows: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ForEach(RuntimeCatalog.entries) { entry in
            row(for: entry)
        }
    }

    @ViewBuilder
    private func row(for entry: RuntimeCatalogEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                Text(entry.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let status = status(for: entry) {
                    Text(status)
                        .font(.caption)
                        .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if model.isRuntimeInstalled(entry) {
                Label("Installed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
            } else if isBusy(with: entry) {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button("Install (\(entry.size / 1_000_000) MB)") {
                    model.installRuntime(entry)
                }
                .disabled(model.isInstallingRuntime)
            }
        }
        .padding(.vertical, 2)
    }

    /// True while this entry, or the runtime it requires, is being installed.
    private func isBusy(with entry: RuntimeCatalogEntry) -> Bool {
        guard let id = stageID else { return false }
        return id == entry.id || id == entry.requires
    }

    private var stageID: String? {
        switch model.runtimeInstallStage {
        case .downloading(let id, _), .verifying(let id), .extracting(let id): return id
        case nil: return nil
        }
    }

    private func status(for entry: RuntimeCatalogEntry) -> String? {
        guard stageID == entry.id else {
            if isBusy(with: entry), let requirement = entry.requires {
                return "Installing \(requirement) first…"
            }
            return nil
        }
        switch model.runtimeInstallStage {
        case .downloading(_, let fraction?): return "Downloading… \(Int(fraction * 100))%"
        case .downloading: return "Downloading…"
        case .verifying: return "Verifying checksum…"
        case .extracting: return "Unpacking…"
        case nil: return nil
        }
    }
}
