import AppKit

/// Positions belong to the column, never to the current number of digits.
/// Each row is drawn independently so pressure can tint just the memory value.
struct MenuBarMergedColumns: Equatable, Sendable {
    struct Cell: Equatable, Sendable {
        enum Content: Equatable, Sendable {
            case value(String)
            case resource(MenuBarResourceItemContent)
        }

        let content: Content
        let tone: MenuBarResourceAccentTone
        let frame: CGRect
    }

    private(set) var cells: [Cell] = []
    private(set) var width: CGFloat = 0

    init(_ items: [MenuBarResourceItemContent]) {
        if items.first?.style == .stacked {
            let byResource = Dictionary(uniqueKeysWithValues: items.map { ($0.resource, $0) })
            appendPair(byResource[.fanSpeed], byResource[.cpuTemperature])
            appendPair(byResource[.cpu], byResource[.memory])
            if let network = byResource[.network] {
                appendNetwork(network.networkSpeed)
            }
            for item in items where item.resource == .power || item.resource == .gpu {
                appendResource(item)
            }
        } else {
            for item in items {
                appendResource(item)
            }
        }
    }

    private mutating func nextColumn(width slot: CGFloat) -> CGRect {
        if !cells.isEmpty { width += MenuBarMergedLayout.itemSpacing }
        let frame = CGRect(x: width, y: 0, width: slot, height: MenuBarResourceRenderer.canvasHeight)
        width += slot
        return frame
    }

    private mutating func appendPair(_ top: MenuBarResourceItemContent?, _ bottom: MenuBarResourceItemContent?) {
        guard top != nil || bottom != nil else { return }
        let frame = nextColumn(width: MenuBarResourceRenderer.pairedWidth)
        let rows = frame.divided(atDistance: frame.height / 2, from: .minYEdge)
        if let top {
            cells.append(Cell(content: .value(top.valueText), tone: top.accentTone, frame: rows.slice))
        }
        if let bottom {
            cells.append(Cell(content: .value(bottom.valueText), tone: bottom.accentTone, frame: rows.remainder))
        }
    }

    private mutating func appendNetwork(_ speed: NetworkSpeed?) {
        let frame = nextColumn(width: MenuBarResourceRenderer.pairedWidth)
        let rows = frame.divided(atDistance: frame.height / 2, from: .minYEdge)
        cells.append(Cell(content: .value(speed?.compactUpload ?? "—"), tone: .normal, frame: rows.slice))
        cells.append(Cell(content: .value(speed?.compactDownload ?? "—"), tone: .normal, frame: rows.remainder))
    }

    private mutating func appendResource(_ item: MenuBarResourceItemContent) {
        let frame = nextColumn(width: MenuBarResourceRenderer.mergedSlotWidth(for: item))
        cells.append(Cell(content: .resource(item), tone: item.accentTone, frame: frame))
    }
}
