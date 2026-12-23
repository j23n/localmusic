import SwiftUI

/// Lyrics that follow the song: the line that's being sung is highlighted and
/// stays in the middle.
struct SyncedLyricsView: View {
    let lines: [SyncedLyricLine]
    let currentTime: Double
    var font: Font = .body
    var lineSpacing: CGFloat = 8
    /// Room above the first line and below the last one, so that they can be
    /// in the middle too.
    var verticalMargin: CGFloat = 0

    /// Binary-searches for the largest index whose timestamp is `<= currentTime`.
    /// Replaces a per-tick linear scan over potentially hundreds of lines.
    /// Exposed as a static helper so tests can verify it without a `View`.
    static func activeIndex(in lines: [SyncedLyricLine], at currentTime: Double) -> Int {
        guard !lines.isEmpty else { return 0 }
        var lo = 0
        var hi = lines.count - 1
        var best = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].timestamp <= currentTime {
                best = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return best
    }

    private var activeIndex: Int {
        Self.activeIndex(in: lines, at: currentTime)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: lineSpacing) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(line.text)
                            .font(font)
                            .fontWeight(index == activeIndex ? .semibold : .regular)
                            .foregroundStyle(index == activeIndex ? .primary : .secondary)
                            .opacity(index == activeIndex ? 1.0 : 0.5)
                            .id(index)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                // Not `contentMargins`, which `scrollTo` leaves out on a Mac.
                .padding(.vertical, verticalMargin)
            }
            .onAppear { proxy.scrollTo(activeIndex, anchor: .center) }
            .onChange(of: activeIndex) { _, newIndex in
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(newIndex, anchor: .center)
                }
            }
        }
    }
}
