import FanBarShared
import SwiftUI

/// How much attention a resource needs. Processors spike briefly and recover, so they warn
/// later than memory, which only fills up; disks are judged by the space left.
enum ResourceLevel: Equatable {
    case normal
    case elevated
    case critical

    struct Thresholds {
        var elevated: Double
        var critical: Double

        static let processor = Thresholds(elevated: 0.7, critical: 0.9)
        static let capacity = Thresholds(elevated: 0.8, critical: 0.9)
    }

    init(fraction: Double?, thresholds: Thresholds) {
        switch fraction ?? 0 {
        case thresholds.critical...: self = .critical
        case thresholds.elevated...: self = .elevated
        default: self = .normal
        }
    }

    /// Combines physical memory utilization with kernel pressure and swap/disk risk,
    /// keeping whichever signals greater urgency.
    init(memory: MemoryBreakdown?, startupDiskFreeBytes: UInt64?) {
        let fraction: Double? = memory.flatMap {
            $0.totalBytes > 0 ? min(1, Double($0.usedBytes) / Double($0.totalBytes)) : nil
        }
        let capacityLevel = ResourceLevel(fraction: fraction, thresholds: .capacity)
        let assessmentLevel: ResourceLevel = switch MemoryPressureAssessment.assess(
            memory: memory,
            startupDiskFreeBytes: startupDiskFreeBytes
        )?.severity {
        case .critical: .critical
        case .warning: .elevated
        case nil: .normal
        }
        self = capacityLevel.severityRank >= assessmentLevel.severityRank ? capacityLevel : assessmentLevel
    }

    private var severityRank: Int {
        switch self {
        case .normal: 0
        case .elevated: 1
        case .critical: 2
        }
    }

    /// Low under 10% or 20 GB free; almost full under 2% or 5 GB.
    init(freeBytes: UInt64?, totalBytes: UInt64?) {
        guard let freeBytes, let totalBytes, totalBytes > 0 else {
            self = .normal
            return
        }
        let free = Double(freeBytes)
        let freeFraction = free / Double(totalBytes)
        let gigabyte = PanelByteFormat.gibibyte
        if free < 5 * gigabyte || freeFraction < 0.02 {
            self = .critical
        } else if free < 20 * gigabyte || freeFraction < 0.10 {
            self = .elevated
        } else {
            self = .normal
        }
    }

    /// Green, orange, red: the same steps as temperature, for load and disk space alike.
    func color(_ palette: PanelPalette) -> Color {
        switch self {
        case .normal: palette.accent
        case .elevated: palette.warm
        case .critical: palette.hot
        }
    }

    /// VoiceOver hears the state the color shows; sighted users read the percentage.
    var spokenName: String? {
        switch self {
        case .normal: nil
        case .elevated: fanBarText("偏高", "High")
        case .critical: fanBarText("很高", "Very high")
        }
    }

    var diskSpokenName: String? {
        switch self {
        case .normal: nil
        case .elevated: fanBarText("空间偏低", "Space low")
        case .critical: fanBarText("空间不足", "Almost full")
        }
    }

    /// On screen, only the critical tier gets a word — elevated is advisory, not
    /// actionable, so color + the percentage already in view is enough and a label
    /// would just read as alarm. VoiceOver still gets `spokenName` at both tiers.
    var visibleName: String? {
        self == .critical ? spokenName : nil
    }
}
