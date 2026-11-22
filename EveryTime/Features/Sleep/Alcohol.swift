import Foundation

/// When to stop drinking alcohol before bed.
enum Alcohol {
    /// Still being cleared at bed it cuts REM and wakes you in the second half of the night (Sleep Foundation: ~4 h).
    static let hoursBeforeBed = 4.0

    static func cutoff(bed: Date) -> Date { bed.addingTimeInterval(-hoursBeforeBed * 3600) }
}
