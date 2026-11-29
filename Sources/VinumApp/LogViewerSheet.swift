import AppKit
import SwiftUI
import VinumCore

/// What the log viewer shows: the bottle's runs and the selected run's text.
@MainActor
final class LogViewerModel: ObservableObject {
    @Published private(set) var logs: [RunLog] = []
    @Published var selectedID: RunLog.ID? {
        didSet { if selectedID != oldValue { loadText() } }
    }
    @Published private(set) var text = ""
    /// Run state per log path: running, exited, or ended without an exit line.
    @Published private(set) var states: [RunLog.ID: RunState] = [:]

    let bottle: Bottle

    init(bottle: Bottle, selecting initial: RunLog.ID?) {
        self.bottle = bottle
        reload()
        selectedID = initial ?? logs.first?.id
        loadText()
    }

    var selected: RunLog? { logs.first { $0.id == selectedID } }

    /// Re-reads the log list, statuses and the selected text (used for live updates).
    func reload() {
        logs = RunLog.list(for: bottle)
        var found: [RunLog.ID: RunState] = [:]
        for log in logs {
            found[log.id] = log.state()
        }
        if found != states { states = found }
        if selectedID == nil { selectedID = logs.first?.id }
        loadText()
    }

    private func loadText() {
        let new = selected?.text() ?? ""
        if new != text { text = new }
    }
}

struct LogViewerSheet: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var viewer: LogViewerModel

    init(bottle: Bottle, selecting initial: RunLog.ID?) {
        _viewer = StateObject(wrappedValue: LogViewerModel(bottle: bottle, selecting: initial))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Run logs for \(viewer.bottle.name)")
                    .font(.headline)
                Spacer()
                Button("Show in Finder") {
                    if let url = viewer.selected?.url {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else {
                        NSWorkspace.shared.open(WineLauncher.logsFolder(for: viewer.bottle))
                    }
                }
                Button("Copy log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(viewer.text, forType: .string)
                }
                .disabled(viewer.text.isEmpty)
                Button("Done") {
                    model.logViewer = nil
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)

            Divider()

            if viewer.logs.isEmpty {
                Text("No runs yet. Logs appear here after you run a program in this bottle.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    List(selection: $viewer.selectedID) {
                        ForEach(viewer.logs) { log in
                            runRow(log)
                                .tag(log.id)
                        }
                    }
                    .frame(minWidth: 200, idealWidth: 230, maxWidth: 300)

                    LogTextView(text: viewer.text)
                        .frame(minWidth: 400)
                }
            }
        }
        .frame(minWidth: 760, idealWidth: 860, minHeight: 480, idealHeight: 560)
        .task {
            // Follow running programs: their logs grow until they exit.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                viewer.reload()
            }
        }
    }

    private func runRow(_ log: RunLog) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(log.program)
            HStack(spacing: 6) {
                Text(log.started.formatted(date: .abbreviated, time: .shortened))
                    .foregroundStyle(.secondary)
                statusBadge(viewer.states[log.id] ?? .unknown)
            }
            .font(.caption)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func statusBadge(_ state: RunState) -> some View {
        switch state {
        case .running:
            Text("Running")
                .foregroundStyle(.blue)
        case .exited(0):
            Text("Exited normally")
                .foregroundStyle(.green)
        case .exited(let code):
            Text("Exited with code \(code)")
                .foregroundStyle(.red)
        case .endedUnknown:
            Text("Ended, status unknown")
                .foregroundStyle(.orange)
                .help("The program stopped while no Vinum was watching it (for example, Vinum quit or was killed).")
        case .unknown:
            Text("Not finished")
                .foregroundStyle(.secondary)
                .help("An older log without run tracking. It may have ended while Vinum was not running.")
        }
    }
}

/// A read-only, selectable, monospaced text view for log output. Wraps NSTextView because a
/// SwiftUI Text does not lay out tens of KB of log text well.
struct LogTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let textView = scroll.documentView as! NSTextView
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView, textView.string != text else { return }
        // Keep following the end of a growing log, unless the reader scrolled up.
        let visible = scroll.documentVisibleRect
        let atBottom = visible.maxY >= textView.bounds.maxY - 20
        textView.string = text
        if atBottom { textView.scrollToEndOfDocument(nil) }
    }
}
