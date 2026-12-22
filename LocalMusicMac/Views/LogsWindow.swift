import AppKit
import SwiftUI

struct LogsWindow: View {
    @State private var logs = LogStore.shared
    @State private var query = ""
    @State private var level: LogStore.Entry.Level?
    @State private var order = [KeyPathComparator(\LogStore.Entry.timestamp, order: .reverse)]

    private var entries: [LogStore.Entry] {
        let query = query.lowercased()
        return logs.entries.filter { entry in
            (level == nil || entry.level == level)
                && (query.isEmpty || entry.messageLowercased.contains(query) || entry.categoryLowercased.contains(query))
        }
        .sorted(using: order)
    }

    var body: some View {
        Table(entries, sortOrder: $order) {
            TableColumn("Time", value: \.timestamp) { entry in
                Text(entry.timestamp, format: .dateTime.hour().minute().second().secondFraction(.fractional(3))).monospacedDigit()
            }
            .width(min: 90, ideal: 110, max: 140)
            TableColumn("Level") { Text($0.level.displayName) }
                .width(min: 50, ideal: 60, max: 90)
            TableColumn("Category", value: \.category)
                .width(min: 60, ideal: 80, max: 120)
            TableColumn("Message") { Text($0.message).textSelection(.enabled).help($0.message) }
        }
        .searchable(text: $query, prompt: "Message or category")
        .toolbar {
            ToolbarItem {
                Picker("Level", selection: $level) {
                    Text("All Levels").tag(LogStore.Entry.Level?.none)
                    ForEach(LogStore.Entry.Level.allCases, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                }
            }
            ToolbarItem {
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logs.asText, forType: .string)
                }
                .help("Copy all logs")
            }
        }
    }
}
