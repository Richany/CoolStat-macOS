import AppKit
import FanBarShared
import SwiftUI
import XCTest
@testable import FanBar

@MainActor
final class CompactMonitorTests: XCTestCase {
    func testMergedBarPairsSixValuesWithoutLabelsArrowsOrAnIcon() throws {
        let freshDefaults = try XCTUnwrap(UserDefaults(suiteName: "MenuBarMergedLayoutTests.fresh.\(UUID().uuidString)"))
        let preferences = MenuBarResourcePreferences(defaults: freshDefaults)
        var usage = SystemUsage()
        usage.cpuFraction = 0.08
        usage.memory = MemoryBreakdown(appBytes: 7, cachedBytes: 0, compressedBytes: 0, totalBytes: 100, swapUsedBytes: nil)
        usage.network = NetworkSpeed(uploadBytesPerSecond: 124 * 1024, downloadBytesPerSecond: 34 * 1024, interfaceName: "en0")
        var thermal = MenuBarThermalResources()
        thermal.record(
            thermal: nil,
            fans: [FanReading(index: 0, minimumRPM: 1_000, currentRPM: 0, maximumRPM: 6_000, isManual: false)]
        )
        let snapshot = MenuBarResourceSnapshot(usage: usage, thermal: thermal)
        let icon = MenuBarIconStyle.stored(freshDefaults.string(forKey: MenuBarIconStyle.preferenceKey))
        XCTAssertFalse(icon.showsGlyph)
        let composition = MenuBarStatusComposition.make(style: icon, displayMode: .iconOnly, reading: nil)

        let state = try XCTUnwrap(MenuBarMergedLayout.makeState(
            displayMode: .iconOnly,
            composition: composition,
            isManual: false,
            snapshot: snapshot,
            preferences: preferences
        ))
        XCTAssertEqual(state.fanReadout, .none)
        XCTAssertEqual(state.fanSlotWidth, 0)
        XCTAssertEqual(state.leadingGap, 0)
        XCTAssertEqual(state.items.map(\.resource), [.fanSpeed, .cpuTemperature, .cpu, .memory, .network])
        XCTAssertEqual(state.columns.cells.map(\.content), [
            .value("0"), .value("—"), .value("8%"), .value("7%"), .value("124K"), .value("34K")
        ])
        XCTAssertEqual(state.toolTip.components(separatedBy: "\n").count, 5)
        XCTAssertTrue(state.toolTip.contains("124KB/s"))
        XCTAssertTrue(state.accessibilityTitle.contains("34KB/s"))
        XCTAssertEqual(state.items[1].valueText, "—")
        XCTAssertEqual(state.items.first?.valueText, "0")
        XCTAssertEqual(state.items.first?.slotBudgetValueText, "99")
    }

    func testColumnsStayFixedAtRestUnderLoadAndAtUnitBoundaries() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "Compact.\(UUID())"))
        let preferences = MenuBarResourcePreferences(defaults: defaults)
        let composition = MenuBarStatusComposition.make(style: .none, displayMode: .iconOnly, reading: nil)
        var frames: [CGRect]?
        for rpm in [-1, 0, 99, 1000, 9999, 10000, 99999] {
            var thermal = MenuBarThermalResources()
            let sample = ThermalReading(
                sampledAt: Date(), cpuCelsius: 40, gpuCelsius: nil,
                cpuHottestCelsius: rpm < 0 ? nil : (rpm > 100 ? 105 : 56)
            )
            thermal.record(thermal: sample, fans: [
                FanReading(index: 0, minimumRPM: 0, currentRPM: rpm, maximumRPM: 99999, isManual: false)
            ])
            var usage = SystemUsage()
            if rpm >= 0 {
                usage.cpuFraction = rpm > 100 ? 1 : 0.02
                usage.memory = MemoryBreakdown(
                    appBytes: rpm > 100 ? 100 : 3, cachedBytes: 0, compressedBytes: 0, totalBytes: 100, swapUsedBytes: nil
                )
                usage.network = NetworkSpeed(uploadBytesPerSecond: Double(rpm), downloadBytesPerSecond: Double(rpm) * 1024)
            }
            let state = try XCTUnwrap(MenuBarMergedLayout.makeState(
                displayMode: .iconOnly, composition: composition, isManual: false,
                snapshot: MenuBarResourceSnapshot(usage: usage, thermal: thermal), preferences: preferences
            ))
            let layout = state.columns.cells.map(\.frame)
            if let frames { XCTAssertEqual(layout, frames) }
            frames = layout
            XCTAssertEqual(state.items[1].title, rpm < 0 ? "—" : (rpm > 100 ? "105°" : "56°"))
            XCTAssertLessThanOrEqual(state.tailWidth + MenuBarMergedLayout.buttonHorizontalInset, 110)
            XCTAssertEqual(state.items.first?.title, rpm < 0 ? "—" : "\(rpm)")
        }
    }

    func testNetworkRatesUseOnlyTheNumberAndUnitBudgetInBothStackedStyles() {
        let font = MenuBarResourceRenderer.stackedValueFont
        func width(_ text: String) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        for rate: Double in [0, 0.5, 999, 1023, 1023 * 1024, 99.99 * 1_048_576, 999 * 1_048_576, 1.2e9] {
            var usage = SystemUsage()
            let speed = NetworkSpeed(uploadBytesPerSecond: rate, downloadBytesPerSecond: rate)
            usage.network = speed
            for style in [MenuBarResourceStyle.stacked, .sparkline] {
                let item = MenuBarResourceItemContent.make(.network, usage: usage, style: style)
                let graph = style == .sparkline ? MenuBarResourceRenderer.sparklineWidth + MenuBarResourceRenderer.sparklineSpacing : 0
                let required = graph + width(speed.compactUpload)
                XCTAssertLessThanOrEqual(MenuBarResourceRenderer.slotWidth(for: item), graph + MenuBarResourceRenderer.pairedWidth)
                XCTAssertGreaterThanOrEqual(MenuBarResourceRenderer.slotWidth(for: item), required)
            }
        }
    }

    func testMemoryPressureAlsoChangesSpokenStatusAndAdaptsToAppearance() throws {
        var usage = SystemUsage()
        usage.memory = MemoryBreakdown(
            appBytes: 64, cachedBytes: 0, compressedBytes: 0, totalBytes: 100, swapUsedBytes: nil, pressureLevel: .normal
        )
        var titles = Set<String>()
        for level in [MemoryPressureLevel.normal, .warning, .critical] {
            usage.memory?.pressureLevel = level
            let content = MenuBarResourceItemContent.make(.memory, usage: usage, style: .stacked)
            titles.insert(content.accessibilityTitle)
            XCTAssertEqual(content.title, "64%")
            if level != .normal {
                let status = level == .critical
                    ? fanBarText("内存压力严重", "Critical memory pressure")
                    : fanBarText("内存压力偏高", "High memory pressure")
                XCTAssertTrue(content.accessibilityTitle.contains(status))
                let light = try XCTUnwrap(MenuBarResourceRenderer.accentColor(for: content.accentTone, isDarkMenuBar: false))
                let dark = try XCTUnwrap(MenuBarResourceRenderer.accentColor(for: content.accentTone, isDarkMenuBar: true))
                XCTAssertNotEqual(light, dark)
            }
        }
        XCTAssertEqual(titles.count, 3)
    }
}

extension CompactMonitorTests {
    func testSleepAndReadFailuresBreakNetworkHistory() {
        let source = FakeFanReadingSource()
        var reading = SystemUsage()
        reading.network = NetworkSpeed(uploadBytesPerSecond: 0, downloadBytesPerSecond: 2_097_152)
        let controller = FanController(
            notificationCenter: nil, widgetSnapshotDestination: .disabled, makeReadingSource: { source },
            readUsage: { reading }, refreshInterval: nil
        )
        controller.refresh()
        XCTAssertEqual(controller.networkHistory.last, 2_097_152)
        controller.handleSystemPowerEvent(.willSleep)
        XCTAssertTrue(controller.networkHistory.isEmpty)
        XCTAssertNil(controller.usage.network)
        controller.handleSystemPowerEvent(.didWake(.full))
        controller.refresh()
        XCTAssertEqual(controller.networkHistory, [2_097_152])
        reading.network = nil
        controller.refresh()
        XCTAssertTrue(controller.networkHistory.isEmpty)
    }

    func testLocalWindowAndSpokenTitlesUseThePersonalBundleName() {
        XCTAssertEqual(MonitorBuild.branded("FanBar 设置", local: true), MonitorBuild.displayName + " 设置")
        XCTAssertEqual(MonitorBuild.branded("FanBar Settings", local: false), "FanBar Settings")
        XCTAssertEqual(MonitorBuild.displayName, "CoolStat")
    }

    func testEveryPreviewStyleDisplaysCriticalMemoryPressure() throws {
        var usage = SystemUsage()
        usage.memory = MemoryBreakdown(
            appBytes: 64, cachedBytes: 0, compressedBytes: 0, totalBytes: 100, swapUsedBytes: nil, pressureLevel: .critical
        )
        for style in MenuBarResourceStyle.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let preview = MenuBarResourcePreviewContent(
                    resource: .memory, style: style, snapshot: MenuBarResourceSnapshot(usage: usage), fixedSlotWidth: true
                )
                let view = NSHostingView(rootView: preview.environment(\.colorScheme, scheme))
                view.setFrameSize(view.fittingSize)
                view.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                var red = 0
                for x in 0..<bitmap.pixelsWide {
                    for y in 0..<bitmap.pixelsHigh {
                        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                        if color.redComponent - color.blueComponent > 0.3 { red += 1 }
                    }
                }
                XCTAssertGreaterThan(red, 5, "\(style), \(scheme)")
            }
        }
    }

    func testHiddenPartnersKeepTheirOwnRowsAndMissingRatesStayDistinctFromZero() {
        var usage = SystemUsage()
        usage.cpuFraction = 0.32
        func columns(_ resources: [MenuBarResource]) -> MenuBarMergedColumns {
            MenuBarMergedColumns(resources.map { .make($0, usage: usage, style: .stacked) })
        }
        let partial = columns([.cpuTemperature, .cpu, .network])
        XCTAssertEqual(partial.cells.map(\.content), [.value("—"), .value("32%"), .value("—"), .value("—")])
        XCTAssertEqual(partial.cells.map { $0.frame.minY }, [9, 0, 0, 9])
        usage.network = NetworkSpeed(uploadBytesPerSecond: 0, downloadBytesPerSecond: 0)
        let network = columns([.network])
        XCTAssertEqual(network.cells.map(\.content), [.value("0B"), .value("0B")])
        XCTAssertEqual(network.width, MenuBarResourceRenderer.pairedWidth)
        XCTAssertEqual(columns([.memory]).cells.first?.frame.minY, 9)
        XCTAssertEqual(columns([.fanSpeed]).cells.first?.frame.minY, 0)
        XCTAssertEqual(columns([.gpu, .power]).cells.count, 2)
    }

    func testLocalLogsAreSeparateFromUpstream() {
        XCTAssertTrue(TemperatureLogPreferences.defaultDirectory.path.hasSuffix("/CoolStat/Logs"))
    }
}

extension CompactMonitorTests {
    func testMergedStripKeepsPressureColorInsideMemoryColumnInBothAppearances() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "Compact.\(UUID())"))
        let preferences = MenuBarResourcePreferences(defaults: defaults)
        for dark in [false, true] {
            for level in [MemoryPressureLevel.normal, .warning, .critical] {
                var usage = SystemUsage()
                usage.cpuFraction = level == .normal ? 0.08 : 1
                usage.memory = MemoryBreakdown(
                    appBytes: level == .normal ? 62 : 91, cachedBytes: 0, compressedBytes: 0,
                    totalBytes: 100, swapUsedBytes: nil, pressureLevel: level
                )
                usage.network = NetworkSpeed(uploadBytesPerSecond: 124 * 1024, downloadBytesPerSecond: 3.2 * 1_048_576)
                var thermal = MenuBarThermalResources()
                let sample = ThermalReading(
                    sampledAt: Date(), cpuCelsius: 40, gpuCelsius: nil, cpuHottestCelsius: level == .normal ? 56 : 87
                )
                thermal.record(thermal: sample, fans: [
                    FanReading(index: 0, minimumRPM: 0, currentRPM: level == .normal ? 0 : 2350, maximumRPM: 6000, isManual: false)
                ])
                let state = try XCTUnwrap(MenuBarMergedLayout.makeState(
                    displayMode: .iconOnly, composition: .make(style: .none, displayMode: .iconOnly, reading: nil),
                    isManual: false, snapshot: MenuBarResourceSnapshot(usage: usage, thermal: thermal), preferences: preferences
                ))
                let bitmap = try renderStrip(state, dark: dark)
                try checkValueCenters(bitmap, state: state, dark: dark)
                try checkOpaqueStrokes(state, dark: dark)
                let memory = state.columns.cells[3].frame
                let start = Int(memory.minX * 2)
                let end = Int(memory.maxX * 2)
                var coloredPixels = 0
                for x in 0..<bitmap.pixelsWide {
                    for y in 0..<bitmap.pixelsHigh {
                        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                              color.redComponent - color.blueComponent > 0.2 else { continue }
                        XCTAssertTrue((start..<end).contains(x))
                        XCTAssertGreaterThanOrEqual(y, bitmap.pixelsHigh / 2)
                        coloredPixels += 1
                    }
                }
                XCTAssertEqual(coloredPixels > 10, level != .normal)
                if ProcessInfo.processInfo.environment["RIC_MONITOR_PREVIEW"] == "1" {
                    let name = "monitor-v05-\(dark ? "dark" : "light")-\(level.rawValue).png"
                    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                        .deletingLastPathComponent().deletingLastPathComponent()
                    try bitmap.representation(using: .png, properties: [:])?.write(to: root.appendingPathComponent(".build/" + name))
                }
            }
        }
    }

    private func checkValueCenters(_ bitmap: NSBitmapImageRep, state: MenuBarMergedStripState, dark: Bool) throws {
        let frames = state.columns.cells.map(\.frame)
        XCTAssertEqual(frames.count, 6)
        for frame in frames {
            let occupied = (Int(frame.minX * 2)..<Int(frame.maxX * 2)).filter { x in
                (Int(frame.minY * 2 + 6)..<Int(frame.maxY * 2 + 6)).contains { y in
                    guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                    let channels = [pixel.redComponent, pixel.greenComponent, pixel.blueComponent]
                    return channels.contains { dark ? $0 > 0.32 : $0 < 0.73 }
                }
            }
            let center = try CGFloat(XCTUnwrap(occupied.first) + XCTUnwrap(occupied.last) + 1) / 4
            XCTAssertEqual(center, frame.midX, accuracy: 1.5)
        }
        let centers = frames.map(\.midX)
        XCTAssertEqual(centers[0], centers[1])
        XCTAssertEqual(centers[2], centers[3])
        XCTAssertEqual(centers[4], centers[5])
        XCTAssertEqual(centers[4] - centers[2], centers[2] - centers[0])
        if ProcessInfo.processInfo.environment["RIC_MONITOR_PREVIEW"] == "1" {
            print("column centers", centers, "width", state.tailWidth + MenuBarMergedLayout.buttonHorizontalInset)
        }
    }

    private func checkOpaqueStrokes(_ state: MenuBarMergedStripState, dark: Bool) throws {
        let bitmap = try renderStrip(state, dark: dark, transparent: true)
        for cell in state.columns.cells {
            let frame = cell.frame
            let hasOpaquePixel = (Int(frame.minX * 2)..<Int(frame.maxX * 2)).contains { x in
                (Int(frame.minY * 2 + 6)..<Int(frame.maxY * 2 + 6)).contains { y in
                    bitmap.colorAt(x: x, y: y)?.alphaComponent == 1
                }
            }
            XCTAssertTrue(hasOpaquePixel, "Expected full opacity in \(cell.content)")
        }
    }

    private func renderStrip(_ state: MenuBarMergedStripState, dark: Bool, transparent: Bool = false) throws -> NSBitmapImageRep {
        let size = NSSize(width: state.tailWidth, height: 24)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let image = NSImage(size: size, flipped: true) { rect in
            if !transparent {
                NSColor(white: dark ? 0.1 : 0.95, alpha: 1).setFill()
                rect.fill()
            }
            let strip = rect.insetBy(dx: 0, dy: 3)
            MenuBarResourceRenderer.drawMergedTail(state, in: strip, ink: dark ? .white : .black, normalOnly: true)
            MenuBarResourceRenderer.drawMergedAccentedItems(state, in: strip, isDarkMenuBar: dark)
            return true
        }
        image.draw(in: NSRect(origin: .zero, size: size))
        return bitmap
    }
}
