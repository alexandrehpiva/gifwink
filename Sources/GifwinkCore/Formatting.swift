import Foundation

public enum Formatting {
    /// "1.4 MB" style size, using the user's locale.
    public static func fileSize(_ byteCount: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: Int64(byteCount))
    }

    /// Duration shown on the HUD and in the popup: "0:07", "1:05", "12:30".
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded(.down)), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Duration of a finished GIF with one decimal below a minute: "7.4 s", otherwise "1:05".
    public static func duration(_ seconds: TimeInterval, secondsSuffix: String) -> String {
        if seconds < 60 {
            return String(format: "%.1f %@", max(seconds, 0), secondsSuffix)
        }
        return clock(seconds)
    }
}
