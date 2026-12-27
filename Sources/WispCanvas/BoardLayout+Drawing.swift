import CoreGraphics

/// Moves and scales natural coordinates into the board's area.
struct Placement {
    let scale: CGFloat
    let x: CGFloat
    let y: CGFloat

    func point(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale + x, y: point.y * scale + y) }

    func rect(_ rect: CGRect) -> CGRect {
        CGRect(origin: point(rect.origin), size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }

    func label(_ label: LaidOutBoard.Label) -> LaidOutBoard.Label { .init(text: label.text, frame: rect(label.frame)) }

    func curve(_ curve: EdgeCurve) -> EdgeCurve {
        EdgeCurve(start: point(curve.start), segments: curve.segments.map {
            .init(control1: point($0.control1), control2: point($0.control2), end: point($0.end))
        })
    }
}

/// What a layout produces, at its natural size and with any origin.
struct Drawing {
    /// Where the content goes on one axis when there is room to spare.
    enum Pin {
        case start
        case middle
        /// Keeps this coordinate in the middle of the area, as far as the bounds allow.
        case at(CGFloat)
    }

    let nodes: [LaidOutBoard.Node]
    let edges: [LaidOutBoard.Edge]
    let groups: [LaidOutBoard.Group]
    let timeline: LaidOutBoard.Timeline?
    let columns: [LaidOutBoard.Column]
    let bars: [LaidOutBoard.Bar]
    let plot: LaidOutBoard.Plot?
    let pinX: Pin
    let pinY: Pin
    let bounds: CGRect

    init(
        nodes: [LaidOutBoard.Node] = [], edges: [LaidOutBoard.Edge] = [], groups: [LaidOutBoard.Group] = [],
        timeline: LaidOutBoard.Timeline? = nil, columns: [LaidOutBoard.Column] = [], bars: [LaidOutBoard.Bar] = [],
        plot: LaidOutBoard.Plot? = nil, pinX: Pin = .start, pinY: Pin = .start
    ) {
        self.nodes = nodes
        self.edges = edges
        self.groups = groups
        self.timeline = timeline
        self.columns = columns
        self.bars = bars
        self.plot = plot
        self.pinX = pinX
        self.pinY = pinY
        let chart = bars.flatMap { [$0.frame, $0.label.frame, $0.valueLabel.frame] } + (plot?.frames ?? [])
        let lines = edges.map(\.curve.bounds) + edges.compactMap(\.label?.frame) + (timeline.map { [$0.bounds] } ?? [])
        let boxes = nodes.map(\.frame) + groups.map(\.frame) + columns.map(\.frame) + lines + chart
        bounds = boxes.dropFirst().reduce(boxes.first ?? .zero) { $0.union($1) }
    }
}

extension Drawing {
    /// Scales shrink in steps, so that a growing board does not change its text size with every new node.
    private static let scaleStep: CGFloat = 0.04

    static func scale(toFit content: CGSize, in area: CGSize) -> CGFloat {
        let exact = min(1, area.width / max(content.width, 1), area.height / max(content.height, 1))
        guard exact < 1, exact > 0.3 else { return exact }
        let stepped = (exact / scaleStep).rounded(.down) * scaleStep
        // A step must not take a board below the size at which it can be read.
        return exact >= BoardLayout.readableScale ? max(stepped, BoardLayout.readableScale) : stepped
    }

    func placement(in area: CGRect) -> Placement {
        let scale = Self.scale(toFit: bounds.size, in: area.size)
        func shift(_ pin: Pin, _ low: CGFloat, _ high: CGFloat, _ areaLow: CGFloat, _ areaHigh: CGFloat) -> CGFloat {
            let (first, last) = (areaLow - low * scale, areaHigh - high * scale)
            switch pin {
            case .start: return first
            case .middle: return (first + last) / 2
            case let .at(value): return max(first, min(last, (areaLow + areaHigh) / 2 - value * scale))
            }
        }
        return Placement(
            scale: scale, x: shift(pinX, bounds.minX, bounds.maxX, area.minX, area.maxX),
            y: shift(pinY, bounds.minY, bounds.maxY, area.minY, area.maxY)
        )
    }

    func placed(by place: Placement) -> Drawing {
        Drawing(
            nodes: nodes.map { $0.placed(by: place) },
            edges: edges.map { $0.with(curve: place.curve($0.curve), label: $0.label.map(place.label)) },
            groups: groups.map { .init(id: $0.id, title: $0.title.map(place.label), frame: place.rect($0.frame)) },
            timeline: timeline?.placed(by: place),
            columns: columns.map { $0.placed(by: place) },
            bars: bars.map {
                .init(label: place.label($0.label), value: $0.value, valueLabel: place.label($0.valueLabel), frame: place.rect($0.frame))
            },
            plot: plot?.placed(by: place), pinX: pinX, pinY: pinY
        )
    }
}

private extension LaidOutBoard.Node {
    func placed(by place: Placement) -> Self {
        Self(
            id: id, text: text, kind: kind, shape: shape.scaled(by: place.scale), frame: place.rect(frame),
            textFrame: place.rect(textFrame), groupID: groupID
        )
    }
}

private extension LaidOutBoard.Timeline {
    var bounds: CGRect {
        CGRect(origin: start, size: .zero).including(end).insetBy(dx: -tickRadius, dy: -tickRadius)
    }

    func placed(by place: Placement) -> Self {
        Self(start: place.point(start), end: place.point(end), tickRadius: tickRadius * place.scale, ticks: ticks.map {
            .init(id: $0.id, center: place.point($0.center), stemEnd: place.point($0.stemEnd))
        })
    }
}

private extension LaidOutBoard.Column {
    func placed(by place: Placement) -> Self {
        Self(frame: place.rect(frame), title: title.map(place.label), items: items.map {
            .init(frame: place.rect($0.frame), label: place.label($0.label))
        })
    }
}

private extension LaidOutBoard.Plot {
    var frames: [CGRect] {
        [frame] + (xTicks + yTicks).map(\.label.frame) + dots.compactMap(\.label?.frame) + [xName, yName].compactMap { $0?.frame }
    }

    func placed(by place: Placement) -> Self {
        func ticks(_ ticks: [Tick]) -> [Tick] {
            ticks.map { .init(position: place.point($0.position), label: place.label($0.label)) }
        }
        return Self(
            frame: place.rect(frame), xTicks: ticks(xTicks), yTicks: ticks(yTicks), dotRadius: dotRadius * place.scale,
            dots: dots.map { .init(center: place.point($0.center), label: $0.label.map(place.label)) },
            xName: xName.map(place.label), yName: yName.map(place.label)
        )
    }
}
