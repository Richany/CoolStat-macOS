import Darwin
import Foundation
import SystemConfiguration

/// Real-time network throughput for the active interface.
struct NetworkSpeed: Equatable, Sendable {
    var uploadBytesPerSecond: Double
    var downloadBytesPerSecond: Double
    var interfaceName: String?

    var uploadText: String { Self.formatRate(uploadBytesPerSecond) }
    var downloadText: String { Self.formatRate(downloadBytesPerSecond) }

    /// Combined single-line summary used by non-stacked styles and accessibility labels.
    var singleLineText: String {
        "↑\(uploadText) ↓\(downloadText)"
    }

    var peakBytesPerSecond: Double {
        max(uploadBytesPerSecond, downloadBytesPerSecond)
    }

    /// Compact rate matching iStat-style menu bar readouts (`0B/s`, `124KB/s`, `3.2MB/s`, `120MB/s`).
    static func formatRate(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return "—" }
        if bytesPerSecond > 0, bytesPerSecond < 1 { return "<1B/s" }
        let kib = 1024.0
        let mib = kib * 1024.0
        let gib = mib * 1024.0

        if bytesPerSecond < kib {
            let rounded = Int(bytesPerSecond.rounded())
            if rounded >= 1024 { return "1KB/s" }
            return "\(rounded)B/s"
        }
        if bytesPerSecond < mib {
            let rounded = Int((bytesPerSecond / kib).rounded())
            if rounded >= 1024 { return "1.0MB/s" }
            return "\(rounded)KB/s"
        }
        if bytesPerSecond < gib {
            let mb = bytesPerSecond / mib
            if mb >= 1023.95 { return "1.0GB/s" }
            if mb >= 99.95 { return "\(Int(mb.rounded()))MB/s" }
            return String(format: "%.1fMB/s", mb)
        }
        let gb = bytesPerSecond / gib
        guard gb < 1024 else { return compactRate(bytesPerSecond) + "B/s" }
        return gb >= 99.95 ? "\(Int(gb.rounded()))GB/s" : String(format: "%.1fGB/s", gb)
    }

    /// Adaptive ceiling for sparkline history (minimum 1 MB/s so idle traffic stays quiet).
    static func normalizedFraction(bytesPerSecond: Double, recentPeak: Double) -> Double {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else { return 0 }
        let scale = max(1_048_576.0, recentPeak)
        return min(1, max(0, bytesPerSecond / scale))
    }

    // Bound each row to three digits and one unit, including unit rollovers.
    static func compactRate(_ rate: Double) -> String {
        guard rate.isFinite, rate >= 0 else { return "—" }
        if rate == 0 { return "0B" }
        if rate < 1 { return "<1B" }
        var value = rate
        for unit in ["B", "K", "M", "G", "T", "P", "E"] {
            if value.rounded() < 1000 {
                if unit != "B", value < 9.95 {
                    return String(format: "%.1f", value) + unit
                }
                return "\(Int(value.rounded()))\(unit)"
            }
            value /= 1024
        }
        return "—"
    }

    var compactUpload: String { Self.compactRate(uploadBytesPerSecond) }
    var compactDownload: String { Self.compactRate(downloadBytesPerSecond) }

    static func normalizedHistory(_ samples: [Double]) -> [Double] {
        let peak = samples.max() ?? 0
        return samples.map { normalizedFraction(bytesPerSecond: $0, recentPeak: peak) }
    }
}

/// Raw cumulative 64-bit byte counters from the kernel routing table.
struct NetworkCounters: Equatable, Sendable {
    var receivedBytes: UInt64
    var sentBytes: UInt64
    var interfaceName: String
    var members: [NetworkCounters] = []

    // An increasing total can hide a reset on one of several active adapters.
    func follows(_ previous: NetworkCounters) -> Bool {
        interfaceName == previous.interfaceName
            && sentBytes >= previous.sentBytes
            && receivedBytes >= previous.receivedBytes
            && members.count == previous.members.count
            && zip(members, previous.members).allSatisfy { $0.0.follows($0.1) }
    }
}

/// Reads real-time upload/download throughput using public `sysctl(NET_RT_IFLIST2)`
/// 64-bit interface counters and `SCDynamicStore` primary-interface detection —
/// the same public macOS approach popularized by `exelban/stats` (MIT).
final class NetworkUsageReader {
    /// Gaps longer than this (e.g. system sleep) reset the baseline to avoid spikes.
    static let maximumSampleGap: TimeInterval = 30

    private let readCounters: () -> NetworkCounters?
    private var previousCounters: NetworkCounters?
    private var previousTimestamp: TimeInterval?

    init(readCounters: @escaping () -> NetworkCounters? = NetworkUsageReader.systemCounters) {
        self.readCounters = readCounters
    }

    func reset() {
        previousCounters = nil
        previousTimestamp = nil
    }

    func sample(uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NetworkSpeed? {
        guard let current = readCounters() else {
            reset()
            return nil
        }
        defer {
            previousCounters = current
            previousTimestamp = uptime
        }
        guard let previous = previousCounters, let previousTime = previousTimestamp else {
            return nil
        }
        return Self.speed(
            previous: previous,
            current: current,
            elapsed: uptime - previousTime
        )
    }

    /// Pure rate computation guarding against interface switches, sleep gaps, and counter resets.
    static func speed(
        previous: NetworkCounters,
        current: NetworkCounters,
        elapsed: TimeInterval
    ) -> NetworkSpeed? {
        guard elapsed > 0,
              elapsed <= maximumSampleGap,
              current.follows(previous) else {
            return nil
        }
        let sentDelta = Double(current.sentBytes - previous.sentBytes)
        let receivedDelta = Double(current.receivedBytes - previous.receivedBytes)
        return NetworkSpeed(
            uploadBytesPerSecond: sentDelta / elapsed,
            downloadBytesPerSecond: receivedDelta / elapsed,
            interfaceName: current.interfaceName
        )
    }

    /// Reads 64-bit interface byte counters via `sysctl([CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0])`.
    static func systemCounters() -> NetworkCounters? {
        let primary = primaryInterfaceName()
        let perInterface = readInterfaceListCounters()
        return selectCounters(from: perInterface, primaryInterface: primary)
    }

    /// Selects the primary interface when available; otherwise sums active physical `en*` interfaces.
    static func selectCounters(
        from entries: [NetworkCounters],
        primaryInterface: String?
    ) -> NetworkCounters? {
        guard !entries.isEmpty else { return nil }
        if let primaryInterface,
           let match = entries.first(where: { $0.interfaceName == primaryInterface }) {
            return match
        }
        let physical = entries.filter { $0.interfaceName.hasPrefix("en") }
        guard !physical.isEmpty else { return nil }
        if physical.count == 1 { return physical[0] }
        let totalReceived = physical.reduce(UInt64(0)) { $0 &+ $1.receivedBytes }
        let totalSent = physical.reduce(UInt64(0)) { $0 &+ $1.sentBytes }
        return NetworkCounters(
            receivedBytes: totalReceived,
            sentBytes: totalSent,
            interfaceName: "en*",
            members: physical.sorted { $0.interfaceName < $1.interfaceName }
        )
    }

    private static func primaryInterfaceName() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "local.ric.coolstat.network" as CFString, nil, nil) else {
            return nil
        }
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            guard let dict = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
                  let name = dict["PrimaryInterface"] as? String,
                  !name.isEmpty else {
                continue
            }
            return name
        }
        return nil
    }

    private static func readInterfaceListCounters() -> [NetworkCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else {
            return []
        }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0, length > 0 else {
            return []
        }

        return buffer.withUnsafeBytes { parse(UnsafeRawBufferPointer(rebasing: $0.prefix(length))) }
    }

    static func parse(_ raw: UnsafeRawBufferPointer) -> [NetworkCounters] {
        var results: [NetworkCounters] = []
        var offset = 0
        while offset + 4 <= raw.count {
            let size = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard size >= 4, size <= raw.count - offset else { return [] }
            defer { offset += size }
            guard Int32(raw[offset + 3]) == RTM_IFINFO2 else { continue }
            guard size >= MemoryLayout<if_msghdr2>.size else { return [] }
            let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
            let mask = IFF_UP | IFF_RUNNING | IFF_LOOPBACK
            guard message.ifm_flags & mask == IFF_UP | IFF_RUNNING else { continue }
            var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
            guard if_indextoname(UInt32(message.ifm_index), &nameBuffer) != nil else { continue }
            let bytes = nameBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            guard let name = String(bytes: bytes, encoding: .utf8), !name.isEmpty else { continue }
            results.append(NetworkCounters(
                receivedBytes: message.ifm_data.ifi_ibytes,
                sentBytes: message.ifm_data.ifi_obytes,
                interfaceName: name
            ))
        }
        return offset == raw.count ? results : []
    }
}
