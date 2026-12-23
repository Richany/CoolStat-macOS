import XCTest
@testable import FanBar

final class NetworkUsageReaderTests: XCTestCase {
    func testFormatRateMatchesCompactUnitsAndRollovers() {
        XCTAssertEqual(NetworkSpeed.formatRate(-10), "—")
        XCTAssertEqual(NetworkSpeed.formatRate(.nan), "—")
        XCTAssertEqual(NetworkSpeed.formatRate(.infinity), "—")
        XCTAssertEqual(NetworkSpeed.formatRate(0), "0B/s")
        XCTAssertEqual(NetworkSpeed.formatRate(512), "512B/s")
        XCTAssertEqual(NetworkSpeed.formatRate(1023.9), "1KB/s")
        XCTAssertEqual(NetworkSpeed.formatRate(34 * 1024), "34KB/s")
        XCTAssertEqual(NetworkSpeed.formatRate(124 * 1024), "124KB/s")
        XCTAssertEqual(NetworkSpeed.formatRate(1023.9 * 1024), "1.0MB/s")
        XCTAssertEqual(NetworkSpeed.formatRate(3.2 * 1024 * 1024), "3.2MB/s")
        XCTAssertEqual(NetworkSpeed.formatRate(120 * 1024 * 1024), "120MB/s")
        XCTAssertEqual(NetworkSpeed.formatRate(1.5 * 1024 * 1024 * 1024), "1.5GB/s")
    }

    func testSpeedUses64BitDeltaAndGuardsAgainstSpikes() throws {
        let base = NetworkCounters(receivedBytes: 10_000_000_000, sentBytes: 5_000_000_000, interfaceName: "en0")
        let next = NetworkCounters(receivedBytes: 10_000_068_000, sentBytes: 5_000_248_000, interfaceName: "en0")

        let normal = try XCTUnwrap(NetworkUsageReader.speed(previous: base, current: next, elapsed: 2))
        XCTAssertEqual(normal.downloadBytesPerSecond, 34_000, accuracy: 0.01)
        XCTAssertEqual(normal.uploadBytesPerSecond, 124_000, accuracy: 0.01)
        XCTAssertEqual(normal.interfaceName, "en0")

        let switched = NetworkCounters(receivedBytes: 99_000_000_000, sentBytes: 99_000_000_000, interfaceName: "en1")
        XCTAssertNil(NetworkUsageReader.speed(previous: base, current: switched, elapsed: 2))
        XCTAssertNil(NetworkUsageReader.speed(previous: base, current: next, elapsed: 60))
        XCTAssertNil(NetworkUsageReader.speed(previous: next, current: base, elapsed: 2))
        XCTAssertNil(NetworkUsageReader.speed(previous: base, current: next, elapsed: 0))
    }

    func testSelectCountersPrefersPrimaryAndSkipsVirtualWhenFallingBack() {
        let entries = [
            NetworkCounters(receivedBytes: 100, sentBytes: 20, interfaceName: "utun3"),
            NetworkCounters(receivedBytes: 200, sentBytes: 40, interfaceName: "awdl0"),
            NetworkCounters(receivedBytes: 300, sentBytes: 60, interfaceName: "en0"),
            NetworkCounters(receivedBytes: 500, sentBytes: 80, interfaceName: "en1")
        ]

        XCTAssertEqual(
            NetworkUsageReader.selectCounters(from: entries, primaryInterface: "utun3")?.interfaceName,
            "utun3"
        )
        let fallback = NetworkUsageReader.selectCounters(from: entries, primaryInterface: nil)
        XCTAssertEqual(fallback?.interfaceName, "en*")
        XCTAssertEqual(fallback?.receivedBytes, 800)
        XCTAssertEqual(fallback?.sentBytes, 140)
    }

    func testReaderWaitsForBaselineAndReturnsRealRateOnSecond() {
        var samples: [NetworkCounters?] = [
            NetworkCounters(receivedBytes: 1000, sentBytes: 2000, interfaceName: "en0"),
            NetworkCounters(receivedBytes: 1000 + 68 * 1024, sentBytes: 2000 + 248 * 1024, interfaceName: "en0")
        ]
        let reader = NetworkUsageReader {
            samples.isEmpty ? nil : samples.removeFirst()
        }

        let first = reader.sample(uptime: 100)
        XCTAssertNil(first)

        let second = reader.sample(uptime: 102)
        XCTAssertEqual(second?.downloadText, "34KB/s")
        XCTAssertEqual(second?.uploadText, "124KB/s")
    }

    func testCompactRatesFitThreeDigitsAndOneUnitAtRollovers() {
        let kib = 1024.0
        let mib = kib * kib
        let examples: [(Double, String)] = [
            (0, "0B"), (0.5, "<1B"), (999, "999B"), (1023, "1.0K"), (1023 * kib, "1.0M"),
            (9.99 * mib, "10M"), (99.99 * mib, "100M"), (999 * mib, "999M"),
            (1023 * mib, "1.0G"), (1.25 * kib * mib, "1.2G"), (.infinity, "—")
        ]
        for (rate, text) in examples {
            XCTAssertEqual(NetworkSpeed.compactRate(rate), text)
        }
    }

    func testMissingBaselineAfterWakeFailureOrAdapterChangeIsNotZeroTraffic() {
        let first = NetworkCounters(receivedBytes: 100, sentBytes: 10, interfaceName: "en0")
        let second = NetworkCounters(receivedBytes: 101, sentBytes: 11, interfaceName: "en1")
        let third = NetworkCounters(receivedBytes: 99999, sentBytes: 9999, interfaceName: "en2")
        var reading = NetworkUsageReader.selectCounters(from: [first, second], primaryInterface: nil)
        let reader = NetworkUsageReader { reading }
        XCTAssertNil(reader.sample(uptime: 1))
        XCTAssertEqual(reader.sample(uptime: 3)?.compactDownload, "0B")
        reading = NetworkUsageReader.selectCounters(from: [second, third], primaryInterface: nil)
        XCTAssertNil(reader.sample(uptime: 5))
        reader.reset()
        XCTAssertNil(reader.sample(uptime: 7))
        reading = nil
        XCTAssertNil(reader.sample(uptime: 9))
        reading = first
        XCTAssertNil(reader.sample(uptime: 11))
        XCTAssertEqual(reader.sample(uptime: 13)?.downloadText, "0B/s")
    }

    func testFallbackChecksEachAdapterForResetsEvenWhenTotalsIncrease() throws {
        let first = NetworkCounters(receivedBytes: 100, sentBytes: 100, interfaceName: "en0")
        var other = NetworkCounters(receivedBytes: 200, sentBytes: 200, interfaceName: "en1")
        let base = try XCTUnwrap(NetworkUsageReader.selectCounters(from: [first, other], primaryInterface: nil))
        other.receivedBytes += 200
        other.sentBytes += 200
        func measured(_ adapter: NetworkCounters) throws -> NetworkSpeed? {
            let next = try XCTUnwrap(NetworkUsageReader.selectCounters(from: [other, adapter], primaryInterface: nil))
            return NetworkUsageReader.speed(previous: base, current: next, elapsed: 2)
        }
        XCTAssertEqual(try measured(first)?.downloadBytesPerSecond, 100)
        XCTAssertNil(try measured(NetworkCounters(receivedBytes: 99, sentBytes: 100, interfaceName: "en0")))
        XCTAssertNil(try measured(NetworkCounters(receivedBytes: 100, sentBytes: 99, interfaceName: "en0")))
    }

    func testTruncatedRoutingMessagesAreDiscarded() {
        for bytes: [UInt8] in [[0, 0, 0, 0], [4, 0, 0, UInt8(RTM_IFINFO2)], [9, 0, 0, 0], [1]] {
            XCTAssertTrue(bytes.withUnsafeBytes(NetworkUsageReader.parse).isEmpty)
        }
    }

    func testHistoryUsesOnePeakForTheWholeWindow() {
        let mib = 1_048_576.0
        let snapshot = MenuBarResourceSnapshot(networkHistory: [mib, 4 * mib, 2 * mib])
        XCTAssertEqual(snapshot.history(for: .network), [0.25, 1, 0.5])
        XCTAssertEqual(NetworkSpeed.normalizedHistory([0, mib / 4]), [0, 0.25])
    }
}
