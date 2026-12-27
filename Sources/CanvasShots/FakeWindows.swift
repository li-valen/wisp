import SwiftUI

/// Colors of an app that has nothing to do with Wisp.
struct FakePalette {
    let desk: [Color]
    let window: Color
    let side: Color
    let line: Color
    let text: Color
    let faint: Color
    let card: Color

    static let light = FakePalette(
        desk: [Color(white: 0.80), Color(red: 0.62, green: 0.74, blue: 0.88)], window: .white, side: Color(white: 0.955),
        line: Color(white: 0.88), text: Color(white: 0.13), faint: Color(white: 0.45), card: Color(white: 0.985)
    )
    static let dark = FakePalette(
        desk: [Color(red: 0.10, green: 0.13, blue: 0.22), Color(red: 0.05, green: 0.05, blue: 0.09)], window: Color(white: 0.115),
        side: Color(white: 0.15), line: Color(white: 0.24), text: Color(white: 0.88), faint: Color(white: 0.58), card: Color(white: 0.17)
    )
}

/// Everything on a fake window sits at a set place, so that the marks can point at it.
struct FakeCanvas<Content: View>: View {
    let palette: FakePalette
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: palette.desk, startPoint: .topLeading, endPoint: .bottomTrailing)
            RoundedRectangle(cornerRadius: 11).fill(palette.window).placed(14, 34, 1172, 712)
            HStack(spacing: 8) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 12, height: 12) }
            }.offset(x: 28, y: 46)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.text).frame(width: 1172, height: 36).offset(x: 14, y: 34)
            content
        }
        .frame(width: MarkFixture.size.width, height: MarkFixture.size.height, alignment: .topLeading)
        .clipped()
    }
}

extension View {
    func placed(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> some View {
        frame(width: width, height: height).offset(x: x, y: y)
    }
}

struct FakeText: View {
    let text: String
    let x: CGFloat
    let y: CGFloat
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    var color: Color
    var design: Font.Design = .default

    var body: some View {
        Text(text).font(.system(size: size, weight: weight, design: design)).foregroundStyle(color).fixedSize().offset(x: x, y: y)
    }
}

struct FakeLightWindow: View {
    private let p = FakePalette.light
    private let menu = ["Home", "Inbox", "Reports", "Projects", "Invoices", "Customers", "Settings"]
    private let rows = [
        ("INV-2041", "Northwind Traders", "$4,200.00", "Paid"), ("INV-2042", "Blue Heron Books", "$860.50", "Sent"),
        ("INV-2043", "Oak & Ember", "$12,400.00", "Late"), ("INV-2044", "Studio Kite", "$2,150.00", "Draft"),
        ("INV-2045", "Harbor Foods", "$640.00", "Paid"), ("INV-2046", "Lumen Labs", "$9,310.25", "Sent"),
        ("INV-2047", "Fern & Co", "$1,075.00", "Paid"),
    ]

    var body: some View {
        FakeCanvas(palette: p, title: "Ledgerly") {
            Rectangle().fill(p.side).placed(14, 90, 230, 656)
            Rectangle().fill(p.line).placed(14, 90, 1172, 1)
            ForEach(Array(menu.enumerated()), id: \.offset) { index, name in
                let y = 104 + CGFloat(index) * 32
                if index == 4 { RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(0.16)).placed(24, y - 6, 210, 28) }
                Image(systemName: ["house", "tray", "chart.bar", "folder", "doc.text", "person.2", "gearshape"][index])
                    .font(.system(size: 13)).foregroundStyle(p.faint).placed(34, y - 1, 18, 18)
                FakeText(text: name, x: 62, y: y, color: p.text)
            }
            buttons
            tiles
            table
            board
        }
    }

    @ViewBuilder private var buttons: some View {
        ForEach(Array(["Filter", "Sort", "Share"].enumerated()), id: \.offset) { index, name in
            RoundedRectangle(cornerRadius: 6).fill(index == 2 ? Color.blue : p.side).placed(858 + CGFloat(index) * 92, 60, 76, 26)
            FakeText(text: name, x: 858 + CGFloat(index) * 92 + 22, y: 65, weight: .medium, color: index == 2 ? .white : p.text)
        }
    }

    @ViewBuilder private var tiles: some View {
        ForEach(Array([("Revenue", "$30,635", "+12%"), ("Overdue", "$12,400", "1 invoice"), ("Customers", "148", "+6")].enumerated()), id: \.offset) { i, t in
            let x = 268 + CGFloat(i) * 280
            RoundedRectangle(cornerRadius: 9).fill(p.card).stroke(p.line).placed(x, 140, 262, 128)
            FakeText(text: t.0, x: x + 16, y: 154, color: p.faint)
            FakeText(text: t.1, x: x + 16, y: 176, size: 28, weight: .bold, color: p.text)
            FakeText(text: t.2, x: x + 16, y: 214, size: 12, color: i == 1 ? .red : .green)
            Path { path in
                for step in 0 ... 12 {
                    let point = CGPoint(x: x + 120 + CGFloat(step) * 10, y: 240 - CGFloat((step * 7 + i * 5) % 11) * 4 - CGFloat(step) * 1.5)
                    step == 0 ? path.move(to: point) : path.addLine(to: point)
                }
            }.stroke(Color.blue, lineWidth: 2)
        }
    }

    @ViewBuilder private var table: some View {
        FakeText(text: "Showing unpaid only", x: 268, y: 304, weight: .medium, color: p.text)
        FakeText(text: "Clear", x: 426, y: 304, color: .blue)
        RoundedRectangle(cornerRadius: 9).fill(p.window).stroke(p.line).placed(268, 346, 440, 300)
        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
            let y = 360 + CGFloat(index) * 41
            if index > 0 { Rectangle().fill(p.line).placed(268, y - 13, 440, 1) }
            FakeText(text: row.0, x: 284, y: y, size: 12, color: p.faint, design: .monospaced)
            FakeText(text: row.1, x: 366, y: y, weight: .medium, color: p.text)
            FakeText(text: row.2, x: 520, y: y, color: p.text)
            Capsule().fill((row.3 == "Late" ? Color.red : row.3 == "Paid" ? .green : .gray).opacity(0.18)).placed(630, y - 3, 58, 22)
            FakeText(text: row.3, x: 645, y: y, size: 12, color: p.text)
        }
    }

    @ViewBuilder private var board: some View {
        ForEach(Array(["To do", "Done"].enumerated()), id: \.offset) { column, name in
            let x = 736 + CGFloat(column) * 224
            RoundedRectangle(cornerRadius: 9).fill(p.side).placed(x, 300, 208, 330)
            FakeText(text: name, x: x + 14, y: 312, weight: .semibold, color: p.text)
            ForEach(0 ..< 3 - column, id: \.self) { index in
                let y = 340 + CGFloat(index) * 92
                RoundedRectangle(cornerRadius: 7).fill(p.window).stroke(p.line).placed(x + 10, y, 188, 80)
                FakeText(text: ["Chase Oak & Ember", "Send March invoices", "Fix tax rate"][index + column], x: x + 22, y: y + 12, weight: .medium, color: p.text)
                FakeText(text: "Due Friday, assigned to Ana", x: x + 22, y: y + 34, size: 11, color: p.faint)
                Circle().fill(Color.purple.opacity(0.5)).placed(x + 22, y + 54, 16, 16)
            }
        }
        RoundedRectangle(cornerRadius: 7).fill(Color.green.opacity(0.85)).placed(1040, 652, 100, 30)
        FakeText(text: "Export", x: 1069, y: 659, weight: .semibold, color: .white)
        Image(systemName: "questionmark.circle.fill").font(.system(size: 22)).foregroundStyle(p.faint).placed(1148, 690, 26, 26)
    }
}

struct FakeDarkWindow: View {
    private let p = FakePalette.dark
    private let code: [(CGFloat, String, Color)] = [
        (0, "import Foundation", .pink), (0, "", .white), (0, "/// Keeps asking until the server answers.", .gray),
        (0, "func poll(_ url: URL) async throws -> Status {", .white), (1, "var attempts = 0", .cyan),
        (1, "while true {", .pink), (2, "let status = try await fetch(url)", .white), (2, "if status.isReady { return status }", .orange),
        (2, "attempts += 1", .white), (1, "}", .white), (0, "}", .white), (0, "", .white),
        (0, "func onChange(_ text: String) {", .white), (1, "search(text)", .cyan), (1, "logger.info(\"searched for \\(text)\")", .green),
        (0, "}", .white), (0, "", .white), (0, "struct Status: Codable {", .pink), (1, "let isReady: Bool", .cyan), (1, "let message: String?", .cyan),
        (0, "}", .white),
    ]
    private let files = ["Package.swift", "Sources", "  App.swift", "  Client.swift", "  Poller.swift", "  Status.swift", "Tests", "  PollerTests.swift", "README.md"]

    var body: some View {
        FakeCanvas(palette: p, title: "Poller.swift") {
            Rectangle().fill(p.side).placed(14, 90, 52, 640)
            Rectangle().fill(p.side.opacity(0.6)).placed(66, 90, 178, 640)
            Rectangle().fill(p.line).placed(14, 90, 1172, 1)
            ForEach(Array(["doc.on.doc", "arrow.triangle.branch", "magnifyingglass", "ladybug", "square.grid.2x2"].enumerated()), id: \.offset) { i, icon in
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(p.faint).placed(24, 104 + CGFloat(i) * 44 - 16, 34, 34)
            }
            ForEach(Array(files.enumerated()), id: \.offset) { i, name in
                if i == 4 { Rectangle().fill(Color.white.opacity(0.09)).placed(66, 100 + CGFloat(i) * 25, 178, 24) }
                FakeText(text: name, x: 80, y: 104 + CGFloat(i) * 25, size: 12.5, color: i == 4 ? p.text : p.faint)
            }
            editor
            panel
        }
    }

    @ViewBuilder private var editor: some View {
        ForEach(Array(code.enumerated()), id: \.offset) { index, line in
            let y = 104 + CGFloat(index) * 21.5
            FakeText(text: "\(index + 1)", x: 258, y: y, size: 12, color: p.faint.opacity(0.7), design: .monospaced)
            FakeText(text: line.1, x: 300 + line.0 * 28, y: y, color: line.2.opacity(0.85), design: .monospaced)
        }
        ForEach(0 ..< 70, id: \.self) { index in
            Rectangle().fill(p.faint.opacity(0.4)).placed(1112, 100 + CGFloat(index) * 5, CGFloat((index * 13) % 47) + 10, 2)
        }
    }

    @ViewBuilder private var panel: some View {
        Rectangle().fill(p.card).placed(244, 566, 942, 164)
        Rectangle().fill(p.line).placed(244, 566, 942, 1)
        ForEach(Array(["$ swift test", "Building for debugging...", "error: test pollStops timed out after 60 seconds", "Executed 14 tests, with 1 failure"].enumerated()), id: \.offset) { i, line in
            FakeText(text: line, x: 262, y: 584 + CGFloat(i) * 23, size: 12.5, color: i == 2 ? .red : p.text.opacity(0.85), design: .monospaced)
        }
        Rectangle().fill(Color.blue.opacity(0.7)).placed(14, 730, 1172, 16)
        FakeText(text: "main", x: 1140, y: 731, size: 11, color: .white)
        Image(systemName: "play.fill").foregroundStyle(p.faint).placed(1110, 42, 22, 22)
        Image(systemName: "square.and.arrow.down").foregroundStyle(p.faint).placed(802, 42, 22, 22)
    }
}
