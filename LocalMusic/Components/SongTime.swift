import Foundation

enum SongTime {
    /// Such as `3:07` or `1:02:45`.
    static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds), hours = total / 3600
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}
