// Scratch renderer for looking at layouts. Not part of the package.
import AppKit
import CoreText
import WispCanvas

func font(_ kind: NodeKind, _ s: CGFloat) -> CTFont {
    let (size, weight): (CGFloat, NSFont.Weight) = kind == .note ? (11.5, .medium) : kind == .start ? (13.5, .semibold) : (13, .medium)
    return NSFont.systemFont(ofSize: size * s, weight: weight)
}
func rich(_ t: String, _ k: NodeKind, _ s: CGFloat, _ c: NSColor, _ center: Bool) -> NSAttributedString {
    let p = NSMutableParagraphStyle(); p.alignment = center ? .center : .left
    return NSAttributedString(string: t, attributes: [.font: font(k, s), .foregroundColor: c, .paragraphStyle: p])
}
func measure(_ t: String, _ k: NodeKind, _ w: CGFloat) -> CGSize {
    let f = CTFramesetterCreateWithAttributedString(rich(t, k, 1, .black, false))
    let z = CTFramesetterSuggestFrameSizeWithConstraints(f, CFRange(), nil, CGSize(width: w, height: 5000), nil)
    return CGSize(width: ceil(z.width), height: ceil(z.height))
}
func hex(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
let plum = hex(0x2A1A2E), coral = hex(0xFF6B4A), cream = hex(0xFFF4E8), sage = hex(0x8FBF9F)

func text(_ l: LaidOutBoard.Label, _ k: NodeKind, _ s: CGFloat, _ c: NSColor, center: Bool = true) {
    rich(l.text, k, s, c, center).draw(with: l.frame.insetBy(dx: -2, dy: 0), options: [.usesLineFragmentOrigin])
}
func draw(_ b: LaidOutBoard, _ g: CGContext) {
    g.setFillColor(cream.cgColor); g.fill(CGRect(origin: .zero, size: b.size))
    if let t = b.title { NSAttributedString(string: t.text, attributes: [.font: NSFont.systemFont(ofSize: 20, weight: .bold), .foregroundColor: plum]).draw(in: t.frame) }
    for r in b.groups { g.setFillColor(sage.withAlphaComponent(0.22).cgColor); g.addPath(NodeShape.rounded(radius: 14).path(in: r.frame)); g.fillPath(); if let t = r.title { text(t, .note, b.scale, plum, center: false) } }
    for c in b.columns { g.setFillColor(sage.withAlphaComponent(0.25).cgColor); g.addPath(NodeShape.rounded(radius: 14).path(in: c.frame)); g.fillPath(); if let t = c.title { text(t, .start, b.scale, plum, center: false) }
        for i in c.items { g.setFillColor(NSColor.white.cgColor); g.addPath(NodeShape.rounded(radius: 9).path(in: i.frame)); g.fillPath(); text(i.label, .step, b.scale, plum, center: false) } }
    if let t = b.timeline {
        g.setStrokeColor(plum.withAlphaComponent(0.3).cgColor); g.setLineWidth(3 * b.scale); g.move(to: t.start); g.addLine(to: t.end); g.strokePath()
        for k in t.ticks { g.setLineWidth(1.5 * b.scale); g.move(to: k.center); g.addLine(to: k.stemEnd); g.strokePath() }
    }
    for e in b.edges {
        g.setStrokeColor(plum.withAlphaComponent(1).cgColor); g.setLineWidth(1.8 * b.scale); g.setLineCap(.round); g.addPath(e.curve.path); g.strokePath()
        let (p, d, s) = (e.curve.end, e.curve.endDirection, 8 * b.scale)
        g.setFillColor(plum.cgColor); g.move(to: p); g.addLine(to: CGPoint(x: p.x - d.dx * s - d.dy * s * 0.55, y: p.y - d.dy * s + d.dx * s * 0.55)); g.addLine(to: CGPoint(x: p.x - d.dx * s + d.dy * s * 0.55, y: p.y - d.dy * s - d.dx * s * 0.55)); g.closePath(); g.fillPath()
        if let l = e.label { text(l, .note, b.scale, hex(0xB8432A)) }
    }
    if let t = b.timeline { for k in t.ticks { g.setFillColor(coral.cgColor); g.fillEllipse(in: CGRect(x: k.center.x - t.tickRadius, y: k.center.y - t.tickRadius, width: t.tickRadius * 2, height: t.tickRadius * 2)) } }
    for n in b.nodes {
        let fill: NSColor = switch n.kind { case .start: coral; case .decision: hex(0xFFD9A8); case .result: sage; case .data: hex(0xE4D7F0); case .note: hex(0xFFFBE0); case .step: .white }
        g.setFillColor(fill.cgColor); g.setStrokeColor(plum.cgColor); g.setLineWidth(1.5 * b.scale)
        g.addPath(n.shape.path(in: n.frame)); g.drawPath(using: .fillStroke)
        rich(n.text, n.kind, b.scale, plum, true).draw(with: n.textFrame.insetBy(dx: -2, dy: 0), options: [.usesLineFragmentOrigin])
    }
    for r in b.bars { g.setFillColor((r.value < 0 ? sage : coral).cgColor); g.addPath(NodeShape.rounded(radius: 5).path(in: r.frame)); g.fillPath(); text(r.label, .note, b.scale, plum, center: false); text(r.valueLabel, .note, b.scale, plum, center: false) }
    if let p = b.plot {
        g.setStrokeColor(plum.withAlphaComponent(0.15).cgColor); g.setLineWidth(1)
        for t in p.xTicks { g.move(to: t.position); g.addLine(to: CGPoint(x: t.position.x, y: p.frame.minY)); g.strokePath(); text(t.label, .note, b.scale, plum) }
        for t in p.yTicks { g.move(to: t.position); g.addLine(to: CGPoint(x: p.frame.maxX, y: t.position.y)); g.strokePath(); text(t.label, .note, b.scale, plum) }
        for d in p.dots { g.setFillColor(coral.cgColor); g.fillEllipse(in: CGRect(x: d.center.x - p.dotRadius, y: d.center.y - p.dotRadius, width: p.dotRadius * 2, height: p.dotRadius * 2)); if let l = d.label { text(l, .note, b.scale, plum) } }
    }
}

func sheet(_ boards: [(Board, CGSize)], columns: Int, to path: String) {
    let cell = CGSize(width: boards.map(\.1.width).max()! + 16, height: boards.map(\.1.height).max()! + 16)
    let rows = (boards.count + columns - 1) / columns
    let size = CGSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows))
    let g = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.setFillColor(NSColor.gray.cgColor); g.fill(CGRect(origin: .zero, size: size))
    g.translateBy(x: 0, y: size.height); g.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
    for (i, (board, s)) in boards.enumerated() {
        g.saveGState(); g.translateBy(x: CGFloat(i % columns) * cell.width + 8, y: CGFloat(i / columns) * cell.height + 8); g.clip(to: CGRect(origin: .zero, size: s))
        draw(BoardLayout.layout(board, in: s, measure: measure), g); g.restoreGState()
    }
    try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func make(_ kind: BoardKind, _ title: String, _ lines: String) -> Board {
    lines.split(separator: "\n").reduce(Board(kind: kind, title: title)) { b, raw in
        let line = raw.trimmingCharacters(in: .whitespaces)
        let q = line.split(separator: "\"", omittingEmptySubsequences: false).map(String.init)
        let w = q[0].split(separator: " ").map(String.init)
        switch w.first {
        case "n": return b.applying(.node(id: w[1], text: q[1], kind: NodeKind(rawValue: q.count > 2 ? q[2].trimmingCharacters(in: .whitespaces) : "") ?? .step))
        case "e": return b.applying(.edge(from: w[1], to: w[2], label: q.count > 1 ? q[1] : ""))
        case "g": return b.applying(.group(id: w[1], title: q[1], members: q[2].split(separator: " ").map(String.init)))
        case "b": return b.applying(.bar(label: q[1], value: Double(q[2].trimmingCharacters(in: .whitespaces))!))
        case "d": let v = q[2].split(separator: " ").map { Double($0)! }; return b.applying(.dot(label: q[1], x: v[0], y: v[1]))
        case "c": return b.applying(.col(title: q[1]))
        case "i": return b.applying(.item(text: q[1]))
        default: return b
        }
    }
}
struct Seeded: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return (seed ^ (seed >> 29)) &* 0x9E37_79B9_7F4A_7C15 }
}
func randomBoard(_ r: inout Seeded, _ kind: BoardKind, _ count: Int, _ extra: Int, groups: Bool) -> Board {
    var b = Board(kind: kind, title: "Random")
    for i in 0 ..< count { b = b.applying(.node(id: "n\(i)", text: String(repeating: "word ", count: .random(in: 1 ... 5, using: &r)), kind: NodeKind.allCases.randomElement(using: &r)!)) }
    for i in 1 ..< count + extra {
        let to = i < count ? i : Int.random(in: 0 ..< count, using: &r)
        let from = i < count ? max(0, i - .random(in: 1 ... 4, using: &r)) : Int.random(in: 0 ..< count, using: &r)
        b = b.applying(.edge(from: "n\(from)", to: "n\(to)", label: i % 4 == 0 ? "label \(i)" : ""))
    }
    return groups ? b.applying(.group(id: "g", title: "A group", members: ["n1", "n2", "n4"])).applying(.group(id: "h", title: "Other", members: ["n3", "n5"])) : b
}
func fake(_ t: String, _ k: NodeKind, _ w: CGFloat) -> CGSize { let f = CGFloat(t.count) * 7; return CGSize(width: min(f, w), height: 17 * max(1, (f / w).rounded(.up))) }
if CommandLine.arguments.dropFirst().first == "bench" {
    var r = Seeded(seed: 11)
    for (name, count, extra, groups) in [("8 nodes", 8, 3, false), ("40 sparse", 40, 5, false), ("40", 40, 20, false), ("40 grouped", 40, 20, true), ("60/120 worst", 60, 61, true)] {
        let boards = (0 ..< 12).map { _ in randomBoard(&r, .flow, count, extra, groups: groups) }
        var times: [Double] = []
        for _ in 0 ..< (CommandLine.arguments.contains("long") ? 400 : 20) { for b in boards {
            let t = DispatchTime.now().uptimeNanoseconds
            _ = BoardLayout.layout(b, in: CGSize(width: 900, height: 560), measure: fake)
            times.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
        } }
        times.sort(); print(name, "median", String(format: "%.3f", times[times.count / 2]), "p95", String(format: "%.3f", times[times.count * 95 / 100]), "ms")
    }
    exit(0)
}
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let m = CGSize(width: 860, height: 540)
let signin = make(.flow, "Signing in", """
n open "Open the app" start
n known "Do we know them?" decision
e open known
n home "Home" result
e known home "yes"
n signup "Sign up" 
e known signup "no"
n verify "Confirm the email address"
e signup verify
e verify home
""")
let ship = make(.flow, "Ship it", """
n try "Write the change" start
n ok "Tests pass?" decision
e try ok
n ship "Ship to users" result
e ok ship "yes"
n fix "Fix it" step
e ok fix "not yet"
e fix try "again"
e fix fix "keep at it"
n watch "Watch the numbers" note
e ship watch
""")
let service = make(.flow, "Service map", """
n app "Mac app" start
n api "API gateway" step
e app api
n auth "Auth" step
n jobs "Job runner" step
e api auth
e api jobs
n users "Users table" data
e auth users "reads"
n queue "Queue" data
e jobs queue
g back "Back end" api auth jobs
g store "Storage" users queue
n log "Local log" note
e app log
e queue app "done"
""")
let chain = make(.flow, "How a bill becomes law", """
n a "Bill is introduced" start
n b "Committee review"
e a b
n c "Floor debate"
e b c
n d "House vote" decision
e c d
n e "Senate vote" decision
e d e
n f "Conference committee"
e e f
n g "President signs" 
e f g
n h "Law" result
e g h
""")
let tree = make(.tree, "Who runs what", """
n ceo "Chief executive" start
n cto "Technology"
e ceo cto
n cfo "Finance"
e ceo cfo
n coo "Operations"
e ceo coo
n web "Web team"
e cto web
n ios "iOS team"
e cto ios
n infra "Infrastructure"
e cto infra
n books "Books"
e cfo books
n ops "Support"
e coo ops
n people "People and hiring"
e coo people
""")
let dense = make(.flow, "Dense", ["ad", "ae", "bd", "bf", "ce", "cf", "dg", "eg", "fh", "ah", "gi", "hi", "ci", "ia"].reduce(into: ([String](), Set<Character>())) { r, e in for c in e where r.1.insert(c).inserted { r.0.append("n \(c) \"Node \(c)\"") }; r.0.append("e \(e.first!) \(e.last!)") }.0.joined(separator: "\n"))
let water = make(.cycle, "The water cycle", """
n sea "Sea" start
n vapor "Water vapor"
e sea vapor "heat"
n cloud "Clouds"
e vapor cloud "cools"
n rain "Rain and snow" result
e cloud rain
e rain sea "rivers"
""")
let habit = make(.cycle, "Habit loop", """
n cue "Cue" start
n crave "Craving"
e cue crave
n act "Response"
e crave act
n win "Reward" result
e act win
n rest "Rest"
e win rest
e rest cue
e act cue "skips ahead"
e cue act
e win win "again"
""")
let space = make(.timeline, "Space race", """
n a "1957: Sputnik orbits the Earth" start
n b "1961: Gagarin, first human in space"
n c "1965: first spacewalk"
n d "1969: people walk on the Moon" result
n e "1971: Salyut 1"
n f "1981: Shuttle"
e a b "4 years"
""")
let leaps = make(.timeline, "Company", """
n a "Founded" start
n b "Seed round"
n c "Launch"
n d "Series A" result
e a b
e b c "9 months"
e a d "3 years"
e b d "18 months"
""")
let rent = make(.compare, "Rent or buy", """
c "Rent"
i "Move whenever you like"
i "No repairs to pay for, the owner does every one"
i "Never yours"
c "Buy"
i "Builds equity over the years"
i "You fix the roof"
""")
let sales = make(.chart, "Sales by region", """
b "North" 1240
b "South" -310.5
b "Everywhere else" 88
b "East" 902.25
""")
let dots = make(.chart, "Price and weight", """
d "Air" 1.24 1099
d "Pro" 1.55 1599
d "Max" 2.14 2499
d "Neo" 1.23 599
d "Studio" 2.1 2450
""")
sheet([(signin, m), (ship, m), (service, m), (chain, m)], columns: 2, to: out + "/a.png")
sheet([(tree, m), (dense, m), (water, m), (habit, m)], columns: 2, to: out + "/b.png")
sheet([(space, m), (leaps, m), (rent, m), (sales, m), (dots, m)], columns: 2, to: out + "/c.png")
let tall = CGSize(width: 400, height: 640)
sheet([(signin, tall), (ship, tall), (service, tall), (space, tall), (leaps, tall), (water, tall), (tree, tall), (chain, tall)], columns: 4, to: out + "/d.png")
func stream(_ b: Board) -> [Board] {
    var steps = [Board(kind: b.kind, title: b.title, groups: b.groups)]
    for (i, n) in b.nodes.enumerated() {
        steps.append(steps.last!.applying(.node(id: n.id, text: n.text, kind: n.kind)))
        let known = Set(b.nodes[...i].map(\.id))
        for e in b.edges where known.contains(e.from) && known.contains(e.to) && (e.from == n.id || e.to == n.id) { steps.append(steps.last!.applying(.edge(from: e.from, to: e.to, label: e.label))) }
    }
    return steps
}
sheet(stream(service).suffix(9).map { ($0, m) }, columns: 3, to: out + "/s1.png")
sheet(stream(dense).suffix(15).map { ($0, m) }, columns: 3, to: out + "/s2.png")
let order = make(.flow, "How an order ships", """
n a "Order placed" start
n b "Card charged"
e a b "instantly"
n c "In stock?" decision
e b c
n d "Reserve the item"
e c d "yes"
n e "Order from supplier"
e c e "no"
n f "Pack the box"
e d f
e e f "two days"
n g "Label printed"
e f g
n h "Courier collects" 
e g h "same evening"
n i "Delivered" result
e h i
n j "Ask for a review" note
e i j
""")
let arch = make(.flow, "Voice companion", """
n mic "Microphone" start
n vad "Speech detector"
e mic vad
n stt "Transcriber"
e vad stt "audio"
n brain "Claude"
e stt brain "text"
n shot "Screenshot" data
e shot brain "image"
n split "Stream splitter"
e brain split "tokens"
n tts "Speech"
e split tts "spoken lines"
n board "Board layout"
e split board "draw lines"
n view "Canvas"
e board view
n out "Speaker" result
e tts out
n mem "Memory" data
e brain mem "saves"
e mem brain "recalls"
g mac "On your Mac" mic vad stt shot split board view tts out
""")
let loose = make(.flow, "Before any lines", "n a \"First thing\"\nn b \"Second thing\"\nn c \"Third\"\nn d \"Fourth\"\nn e \"Fifth\"\nn f \"Sixth\"\nn g \"Seventh\"")
let ring8 = make(.cycle, "Product loop", (0 ..< 8).map { "n n\($0) \"\(["Talk to users", "Pick the sharpest problem", "Sketch", "Build a rough version", "Watch people use it", "Fix what confuses them", "Ship", "Measure"][$0])\"" }.joined(separator: "\n") + "\n" + (0 ..< 8).map { "e n\($0) n\(($0 + 1) % 8)" }.joined(separator: "\n") + "\ne n4 n2 \"start over\"\ne n7 n1 \"surprise\"")
let bigTree = make(.tree, "Animals", """
n a "Animals" start
n v "Vertebrates"
e a v
n i "Invertebrates"
e a i
n m "Mammals"
e v m
n b "Birds"
e v b
n r "Reptiles"
e v r
n f "Fish"
e v f
n in "Insects"
e i in
n mo "Molluscs"
e i mo
n w "Whales" result
e m w
n p "Primates"
e m p
n bats "Bats"
e m bats
n oct "Octopus" result
e mo oct
n bee "Bees"
e in bee
n ant "Ants"
e in ant
""")
sheet([(order, m), (arch, m), (loose, m), (ring8, m), (bigTree, m), (space, m)], columns: 2, to: out + "/e.png")
let slim = CGSize(width: 420, height: 560)
sheet([(order, slim), (arch, slim), (ring8, slim), (bigTree, slim)], columns: 4, to: out + "/f.png")
