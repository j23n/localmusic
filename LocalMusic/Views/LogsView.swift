import CoreTransferable
import SwiftUI

struct LogsView: View {
    @State private var filterLevel: LogStore.Entry.Level? = nil
    @State private var searchText = ""
    @State private var isFollowing = true
    @State private var showCopyAlert = false
    @State private var logStore = LogStore.shared

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private var filteredEntries: [LogStore.Entry] {
        let needle = searchText.lowercased()
        return logStore.entries.filter { entry in
            if let level = filterLevel, entry.level != level { return false }
            if !needle.isEmpty {
                return entry.messageLowercased.contains(needle)
                    || entry.categoryLowercased.contains(needle)
            }
            return true
        }
    }

    private var levelColors: [LogStore.Entry.Level: Color] {
        [.debug: .blue, .info: .green, .warning: .orange, .error: .red]
    }

    var body: some View {
        contentBody
            .navigationTitle("Logs")
            .inlineTitle()
            .searchable(text: $searchText, prompt: "Filter by message or category")
            .onAppear { isFollowing = true }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    filterMenu

                    Button {
                        isFollowing.toggle()
                    } label: {
                        Image(systemName: isFollowing ? "arrow.down.circle.fill" : "arrow.down.circle")
                    }
                    .help(isFollowing ? "Auto-scrolling to latest" : "Scroll to latest paused")

                    Button {
                        Clipboard.copy(logStore.asText)
                        showCopyAlert = true
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }

                    ShareLink(item: LogFile(), preview: SharePreview("LocalMusic logs"))
                }
            }
            .alert("Copied", isPresented: $showCopyAlert) {
                Button("OK") {}
            } message: {
                Text("Logs copied to clipboard")
            }
    }

    @ViewBuilder
    private var contentBody: some View {
        if filteredEntries.isEmpty {
            ContentUnavailableView {
                Label(searchText.isEmpty ? "No Logs" : "No Matching Logs",
                      systemImage: "doc.text.magnifyingglass")
            } description: {
                Text(searchText.isEmpty
                     ? "Logs will appear here as the app runs."
                     : "Try a different search term or filter.")
            }
        } else {
            logsList
        }
    }

    @ViewBuilder
    private var logsList: some View {
        ScrollViewReader { proxy in
            List(filteredEntries, id: \.id) { entry in
                logListRow(for: entry)
                    .id(entry.id)
            }
            .listStyle(.plain)
            .task(id: filteredEntries.last?.id) {
                guard isFollowing else { return }
                await scrollToLatest(using: proxy, animated: false)
            }
            .onChange(of: isFollowing) { _, following in
                guard following else { return }
                Task { await scrollToLatest(using: proxy, animated: true) }
            }
        }
    }

    /// Scrolls to the most recent filtered entry, deferring past the current
    /// runloop so SwiftUI's `List` has time to flush its data-source update to
    /// the underlying `UICollectionView`. Re-validates the target after the
    /// yields so a concurrent filter change or entry eviction can't ask the
    /// collection view to scroll to an index it no longer has.
    @MainActor
    private func scrollToLatest(using proxy: ScrollViewProxy, animated: Bool) async {
        guard let targetID = filteredEntries.last?.id else { return }
        await Task.yield()
        await Task.yield()
        guard !Task.isCancelled, filteredEntries.last?.id == targetID else { return }
        if animated {
            withAnimation { proxy.scrollTo(targetID, anchor: .bottom) }
        } else {
            proxy.scrollTo(targetID, anchor: .bottom)
        }
    }

    private func logListRow(for entry: LogStore.Entry) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(levelColors[entry.level] ?? .gray)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Self.timeFormatter.string(from: entry.timestamp))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(entry.category)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.1))
                        .cornerRadius(4)

                    Spacer()

                    Text(entry.level.displayName)
                        .font(.caption2)
                        .foregroundStyle(levelColors[entry.level] ?? .gray)
                }

                Text(entry.message)
                    .font(.caption)
                    .lineLimit(3)
                    .foregroundStyle(.primary)
            }
        }
        .padding(.vertical, 4)
    }

    private var filterMenu: some View {
        Menu {
            Button {
                filterLevel = nil
            } label: {
                HStack {
                    if filterLevel == nil { Image(systemName: "checkmark") }
                    Text("All")
                }
            }

            Divider()

            ForEach(LogStore.Entry.Level.allCases, id: \.self) { level in
                Button {
                    filterLevel = level
                } label: {
                    HStack {
                        if filterLevel == level { Image(systemName: "checkmark") }
                        Text(level.displayName)
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
        }
    }
}

/// The log as a file, written when the person shares it.
private struct LogFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { _ in
            let text = await MainActor.run { LogStore.shared.asText }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("localmusic-logs.txt")
            try text.write(to: file, atomically: true, encoding: .utf8)
            return SentTransferredFile(file)
        }
    }
}

#Preview {
    NavigationStack { LogsView() }
}
