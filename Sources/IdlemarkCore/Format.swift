import Foundation

public enum Format {
    /// 1.2 GB, 340 MB, 12 KB. Uses 1 GB = 1024 MB, like Activity Monitor.
    public static func bytes(_ value: UInt64) -> String {
        let kilobytes = Double(value) / 1024
        if kilobytes < 1000 { return "\(Int(kilobytes.rounded())) KB" }
        let megabytes = kilobytes / 1024
        if megabytes < 1000 { return "\(Int(megabytes.rounded())) MB" }
        let gigabytes = megabytes / 1024
        return String(format: gigabytes < 99.95 ? "%.1f GB" : "%.0f GB", gigabytes)
    }

    /// Disk space, counted like Finder: 1 GB = 1000 MB.
    public static func disk(_ value: UInt64) -> String {
        let megabytes = Double(value) / 1_000_000
        if megabytes < 1 { return "\(value / 1000) KB" }
        if megabytes < 999.5 { return "\(Int(megabytes.rounded())) MB" }
        let gigabytes = megabytes / 1000
        return String(format: gigabytes < 99.95 ? "%.1f GB" : "%.0f GB", gigabytes)
    }

    /// Installed memory is always a whole number: 16 GB, not 16.0 GB.
    public static func installed(_ value: UInt64) -> String {
        "\(Int((Double(value) / 1_073_741_824).rounded())) GB"
    }

    public static func cpu(_ percent: Double) -> String {
        percent < 0.05 ? "0%" : String(format: percent < 10 ? "%.1f%%" : "%.0f%%", percent)
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        bytesPerSecond < 1024 ? "–" : bytes(UInt64(bytesPerSecond)) + "/s"
    }

    /// 4 min, 1 hr, 2 hr 15 min.
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "under 1 min" }
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(rest) min"
    }
}
