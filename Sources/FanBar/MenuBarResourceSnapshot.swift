import FanBarShared
import Foundation

/// How enabled resource indicators sit relative to the main fan status item.
enum MenuBarResourceArrangement: String, CaseIterable, Identifiable, Sendable {
    case merged
    case separate

    static let preferenceKey = "fanbar.menuBarResource.arrangement"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .merged: fanBarText("紧凑合并", "Merged")
        case .separate: fanBarText("独立显示", "Separate")
        }
    }

    var detail: String {
        switch self {
        case .merged:
            fanBarText("与风扇项合为一组，消除多余间距", "Combine with FanBar into one tight group")
        case .separate:
            fanBarText("每项独立占位，按住 ⌘ 拖动位置", "Separate items; ⌘-drag directly in the menu bar")
        }
    }
}

/// Pure value snapshot of the live readings and recent history needed by the
/// menu bar and its settings previews.
struct MenuBarResourceSnapshot: Equatable, Sendable {
    /// Sixty seconds at the two-second refresh cadence.
    static let historySampleCount = FanController.usageHistorySampleCount
    /// Two-second samples across a sleep or relaunch gap must not be stitched
    /// into one continuous one-minute sparkline.
    static let maximumPowerHistoryGap: TimeInterval = 60
    /// Bridges `SMCClient`'s 30 s optional-key retry window so a single missed
    /// `PSTR` read renders an honest `"—"` in place rather than tearing down
    /// and recreating the menu bar item or shifting merged width.
    static let powerSlotGraceAge: TimeInterval = 40

    let usage: SystemUsage
    let power: SystemPowerReadout?
    let isPowerAvailable: Bool
    let cpuHistory: [Double]
    let memoryHistory: [Double]
    let gpuHistory: [Double]
    let networkHistory: [Double]
    let powerHistory: [Double]
    let thermal: MenuBarThermalResources
    let temperatureUnit: FanBarTemperatureUnit

    init(
        usage: SystemUsage = SystemUsage(),
        power: SystemPowerReadout? = nil,
        powerBridged: Bool = false,
        cpuHistory: [Double] = [],
        memoryHistory: [Double] = [],
        gpuHistory: [Double] = [],
        networkHistory: [Double] = [],
        powerHistory: [Double] = [],
        thermal: MenuBarThermalResources = MenuBarThermalResources(),
        temperatureUnit: FanBarTemperatureUnit = .celsius
    ) {
        self.usage = usage
        self.power = power
        isPowerAvailable = power != nil || powerBridged
        self.cpuHistory = cpuHistory
        self.memoryHistory = memoryHistory
        self.gpuHistory = gpuHistory
        self.networkHistory = networkHistory
        self.powerHistory = powerHistory
        self.thermal = thermal
        self.temperatureUnit = temperatureUnit
    }

    static func make(
        usage: SystemUsage,
        temperatureHistory: [ThermalReading],
        cpuHistory: [Double],
        memoryHistory: [Double],
        gpuHistory: [Double],
        networkHistory: [Double] = [],
        now: Date = Date(),
        thermal: MenuBarThermalResources = MenuBarThermalResources(),
        temperatureUnit: FanBarTemperatureUnit = .celsius
    ) -> MenuBarResourceSnapshot {
        let power = SystemPowerReadout.current(from: temperatureHistory, now: now)
        let hasFreshThermalSample = temperatureHistory.last.map {
            now.timeIntervalSince($0.sampledAt) <= SystemPowerReadout.maximumSampleAge
        } ?? false
        let hasRecentPlausiblePower = hasFreshThermalSample && temperatureHistory.reversed().contains { sample in
            now.timeIntervalSince(sample.sampledAt) <= powerSlotGraceAge
                && SystemPowerReadout.plausible(sample.systemWatts) != nil
        }
        let powerHistory = normalizedPowerHistory(from: temperatureHistory, now: now)
        return MenuBarResourceSnapshot(
            usage: usage,
            power: power,
            powerBridged: hasRecentPlausiblePower,
            cpuHistory: cpuHistory,
            memoryHistory: memoryHistory,
            gpuHistory: gpuHistory,
            networkHistory: networkHistory,
            powerHistory: powerHistory,
            thermal: thermal,
            temperatureUnit: temperatureUnit
        )
    }

    /// Normalizes the trailing contiguous run of valid power readings from the
    /// last minute into `0...1` using an adaptive ceiling of at least 50 W.
    static func normalizedPowerHistory(
        from samples: [ThermalReading],
        now: Date = Date()
    ) -> [Double] {
        guard SystemPowerReadout.current(from: samples, now: now) != nil else { return [] }
        let recent = Array(samples.suffix(historySampleCount))
        var wattsReversed: [Double] = []
        var nextSampledAt: Date?
        for sample in recent.reversed() {
            if let nextSampledAt,
               abs(nextSampledAt.timeIntervalSince(sample.sampledAt)) > maximumPowerHistoryGap {
                break
            }
            guard let watts = SystemPowerReadout.plausible(sample.systemWatts) else { break }
            wattsReversed.append(watts)
            nextSampledAt = sample.sampledAt
        }
        guard !wattsReversed.isEmpty else { return [] }
        let watts = Array(wattsReversed.reversed())
        let peak = watts.max() ?? 0
        let scale = max(50.0, ceil(peak / 10.0) * 10.0)
        return watts.map { min(max($0 / scale, 0), 1) }
    }

    /// Whole-system power is hidden on Macs without `PSTR`. Once `PSTR` has
    /// read plausibly within `powerSlotGraceAge`, the slot stays visible during
    /// a brief retry gap and displays `"—"` rather than `0 W` or jumping width.
    func isAvailable(_ resource: MenuBarResource) -> Bool {
        switch resource {
        case .cpu, .memory, .gpu, .cpuTemperature, .fanSpeed, .network: true
        case .power: isPowerAvailable
        }
    }

    func valueText(for resource: MenuBarResource, style: MenuBarResourceStyle) -> String {
        valueText(for: resource, compact: resource.usesCompactValue(in: style))
    }

    func valueText(for resource: MenuBarResource, compact: Bool) -> String {
        switch resource {
        case .cpu, .memory, .gpu:
            return resource.valueText(for: usage)
        case .power:
            guard let power else { return "—" }
            return compact ? power.compactValueText : power.valueText
        case .cpuTemperature:
            guard let celsius = thermal.cpuCelsius else { return "—" }
            return temperatureText(celsius: celsius, compact: compact)
        case .fanSpeed:
            guard let rpm = thermal.averageFanRPM else { return "—" }
            return fanSpeedText(rpm: rpm, compact: compact)
        case .network:
            guard let network = usage.network else { return "—" }
            return network.singleLineText
        }
    }

    func widestValueText(for resource: MenuBarResource, style: MenuBarResourceStyle) -> String {
        widestValueText(for: resource, compact: resource.usesCompactValue(in: style))
    }

    func widestValueText(for resource: MenuBarResource, compact: Bool) -> String {
        switch resource {
        case .cpu, .memory, .gpu:
            "100%"
        case .power:
            compact ? SystemPowerReadout.widestCompactValueText : SystemPowerReadout.widestValueText
        case .cpuTemperature:
            temperatureText(celsius: 150, compact: compact)
        case .fanSpeed:
            fanSpeedText(rpm: 99_999, compact: compact)
        case .network:
            compact ? "999M" : "↑9999MB/s ↓9999MB/s"
        }
    }

    func slotBudgetValueText(for resource: MenuBarResource, style: MenuBarResourceStyle) -> String {
        slotBudgetValueText(for: resource, compact: resource.usesCompactValue(in: style))
    }

    /// Compact tiered budgets so live slots stay narrow without jittering.
    func slotBudgetValueText(for resource: MenuBarResource, compact: Bool) -> String {
        switch resource {
        case .cpu, .memory, .gpu:
            let reachesThreeDigits = (resource.roundedPercent(for: usage) ?? 0) >= 100
            return reachesThreeDigits ? "100%" : "99%"
        case .power:
            let reachesThreeDigits = (power?.watts ?? 0) >= 100
            if reachesThreeDigits {
                return compact ? SystemPowerReadout.widestCompactValueText : SystemPowerReadout.widestValueText
            }
            return compact ? SystemPowerReadout.twoDigitCompactValueText : SystemPowerReadout.twoDigitValueText
        case .cpuTemperature:
            let displayed = thermal.cpuCelsius.map { temperatureUnit.roundedDegrees(fromCelsius: $0) } ?? 0
            let needsThreeDigits = displayed >= 100 || displayed < -9
            let budgetCelsius = needsThreeDigits ? 150.0 : temperatureUnit.celsius(fromValue: 99)
            return temperatureText(celsius: budgetCelsius, compact: compact)
        case .fanSpeed:
            let rpm = thermal.averageFanRPM ?? 0
            if compact {
                if rpm >= 10_000 { return "99999" }
                if rpm >= 1_000 { return "9999" }
                if rpm >= 100 { return "999" }
                return "99"
            }
            return fanSpeedText(rpm: rpm >= 10_000 ? 99_999 : 9_999, compact: compact)
        case .network:
            return widestValueText(for: resource, compact: compact)
        }
    }

    func accessibilityTitle(for resource: MenuBarResource) -> String {
        if resource == .power, let power {
            return power.accessibilityLabel
        }
        if resource == .memory, let pressure = usage.memory?.pressureLevel, pressure != .normal {
            let status = pressure == .critical
                ? fanBarText("内存压力严重", "Critical memory pressure")
                : fanBarText("内存压力偏高", "High memory pressure")
            return [resource.title, valueText(for: resource, compact: false), status].joined(separator: ", ")
        }
        if resource == .network, let network = usage.network {
            let interface = network.interfaceName.map { " (\($0))" } ?? ""
            return fanBarFormat(
                "网速%@，上传 %@，下载 %@",
                "Network speed%@, upload %@, download %@",
                interface,
                network.uploadText,
                network.downloadText
            )
        }
        return "\(resource.title), \(valueText(for: resource, compact: false))"
    }

    func history(for resource: MenuBarResource) -> [Double] {
        switch resource {
        case .cpu: cpuHistory
        case .memory: memoryHistory
        case .gpu: gpuHistory
        case .network: NetworkSpeed.normalizedHistory(networkHistory)
        case .power: powerHistory
        case .cpuTemperature: thermal.temperatureHistory
        case .fanSpeed: thermal.fanHistory
        }
    }

    private func temperatureText(celsius: Double, compact: Bool) -> String {
        compact ? temperatureUnit.formatCompact(celsius: celsius) : temperatureUnit.formatWhole(celsius: celsius)
    }

    private func fanSpeedText(rpm: Int, compact: Bool) -> String {
        if compact {
            return "\(rpm)"
        }
        let number = FanBarNumberFormatter.grouped(rpm)
        return fanBarFormat("%@ RPM", "%@ RPM", number)
    }
}

/// Resolved preference state shared between `MenuBarResourcePreferences` and
/// SwiftUI settings/preview views so upgrade migration rules stay in one place.
struct MenuBarResourceSettingsState: Equatable {
    static let legacyResources: [MenuBarResource] = [.cpu, .memory, .gpu]

    let arrangement: MenuBarResourceArrangement
    let unifiedStyle: MenuBarResourceStyle
    private let enabledResources: [MenuBarResource: Bool]

    static func resolve(
        arrangementRaw: String?,
        unifiedStyleRaw: String?,
        enabledResources: [MenuBarResource: Bool],
        legacyStyles: [MenuBarResource: String]
    ) -> MenuBarResourceSettingsState {
        let arrangement = resolveArrangement(arrangementRaw)
        let unifiedStyle = resolveUnifiedStyle(
            unifiedStyleRaw,
            enabledResources: enabledResources,
            legacyStyles: legacyStyles
        )
        return MenuBarResourceSettingsState(
            arrangement: arrangement,
            unifiedStyle: unifiedStyle,
            enabledResources: enabledResources
        )
    }

    func isEnabled(_ resource: MenuBarResource) -> Bool {
        enabledResources[resource] ?? false
    }

    /// Plan A applies one style across all resources so the settings rows,
    /// preview strip, and live menu bar never disagree — including on upgrade.
    func style(for _: MenuBarResource) -> MenuBarResourceStyle {
        unifiedStyle
    }

    func visibleResources(for snapshot: MenuBarResourceSnapshot) -> [MenuBarResource] {
        MenuBarResource.allCases.filter { isEnabled($0) && snapshot.isAvailable($0) }
    }

    private static func resolveArrangement(_ rawValue: String?) -> MenuBarResourceArrangement {
        guard let rawValue else { return .merged }
        return MenuBarResourceArrangement(rawValue: rawValue) ?? .merged
    }

    private static func resolveUnifiedStyle(
        _ rawValue: String?,
        enabledResources: [MenuBarResource: Bool],
        legacyStyles: [MenuBarResource: String]
    ) -> MenuBarResourceStyle {
        if let rawValue, !rawValue.isEmpty {
            return MenuBarResourceStyle.resolve(rawValue)
        }
        let enabledLegacy = legacyResources.filter { enabledResources[$0] == true }
        if !enabledLegacy.isEmpty {
            for resource in enabledLegacy {
                if let legacy = legacyStyles[resource] {
                    return MenuBarResourceStyle.resolve(legacy)
                }
            }
            return .stacked
        }
        for resource in legacyResources {
            if let legacy = legacyStyles[resource] {
                return MenuBarResourceStyle.resolve(legacy)
            }
        }
        return .stacked
    }
}

/// Copy decisions for the System Resources settings card.
enum MenuBarResourceSettingsCopy {
    static var sectionTitle: String { fanBarText("系统资源", "System resources") }
    static var arrangementTitle: String { fanBarText("排列方式", "Arrangement") }
    static var styleTitle: String { fanBarText("显示样式", "Style") }
    static var styleSubtitle: String {
        fanBarText("应用于所有资源项目", "Applies to all resource items")
    }

    static var unavailableBadge: String { fanBarText("暂不可用", "Unavailable") }
    static var noData: String { fanBarText("无读数", "No data") }

    static func footer(
        arrangement: MenuBarResourceArrangement,
        powerEnabled: Bool,
        powerAvailable: Bool
    ) -> String {
        if powerEnabled, !powerAvailable {
            return fanBarText(
                "本机当前未读取到整机功耗（PSTR），已自动从菜单栏隐藏，不会显示 0 W。",
                "Whole-system power (PSTR) is unavailable on this Mac, so it hides from the menu bar instead of showing 0 W."
            )
        }
        switch arrangement {
        case .merged:
            return fanBarText(
                "合并后点击任意位置均可打开面板；整机功耗来自 SMC（每 2 秒更新），读不到时自动隐藏。",
                "Click anywhere in the merged item to open the panel. Power comes from SMC every 2 s and hides when unavailable."
            )
        case .separate:
            return fanBarText(
                "每项独立显示在菜单栏中，按住 ⌘ 拖动位置；点击可打开面板，CPU、内存与 GPU 会突出对应资源。",
                "Each item appears separately; ⌘-drag to reorder. Click to open the panel; CPU, Memory & GPU highlight that resource."
            )
        }
    }
}

extension FanController {
    var menuBarResourceSnapshot: MenuBarResourceSnapshot {
        MenuBarResourceSnapshot.make(
            usage: usage,
            temperatureHistory: temperatureHistory,
            cpuHistory: cpuHistory,
            memoryHistory: memoryHistory,
            gpuHistory: gpuHistory,
            networkHistory: networkHistory,
            thermal: menuBarThermalResources,
            temperatureUnit: .current
        )
    }
}
