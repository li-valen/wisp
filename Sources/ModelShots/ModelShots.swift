// Draws every model from five sides, taken apart, and as it turns:  swift run -c release ModelShots <folder> [<name>]
// The same as frames of a film:                                    swift run -c release ModelShots --film <folder> [<name>]
// How long a frame takes:                                          swift run -c release ModelShots --time
// In a window, to turn it by hand:                                 swift run -c release ModelShots --window [<name>]
import AppKit
import SwiftUI
import WispCanvas
import WispModels

@MainActor
struct Shots {
    let folder: URL
    let renderer: ModelRenderer

    private static let paper = CGSize(width: 620, height: 460), small = CGSize(width: 360, height: 270)
    private static let sides: [(name: String, turn: Double, pitch: Double)] = [("front", 0, 0), ("left", -62, 4), ("right", 70, 2), ("above", 12, 44), ("back", 180, 0)]

    enum Failure: Error { case render(String) }

    private func sheet(_ image: CGImage, _ size: CGSize) -> some View {
        ZStack {
            Rectangle().fill(LinearGradient(colors: [CanvasTheme.light.paper.color, CanvasTheme.light.paperShade.color], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(decorative: image, scale: 2)
        }
        .frame(width: size.width, height: size.height)
    }

    private func save(_ view: some View, as name: String) throws {
        let picture = ImageRenderer(content: view)
        picture.scale = 2
        guard let image = picture.cgImage, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.render(name) }
        try data.write(to: folder.appendingPathComponent(name + ".png"))
    }

    private func image(_ model: Model, turned: Double = 0, raised: Double = 0, pose: ModelPose = .rest, lit: String? = nil, _ size: CGSize) throws -> some View {
        let view = Viewpoint(yaw: model.view.yaw + turned, pitch: model.view.pitch + raised)
        return sheet(try renderer.image(of: model, from: view, pose: pose, lit: lit, size: size), size)
    }

    /// With the light on one part, and its name beside it.
    private func named(_ model: Model, _ id: String, turned: Double = 0, _ size: CGSize) throws -> some View {
        let view = Viewpoint(yaw: model.view.yaw + turned, pitch: model.view.pitch), part = model.parts.first { $0.id == id }
        guard let part, let (spot, place) = model.name(of: id, from: view, size: size) else { throw Failure.render(id) }
        let picture = sheet(try renderer.image(of: model, from: view, lit: id, size: size), size)
        return ZStack(alignment: .topLeading) {
            picture
            ModelName(part.name, at: place, for: spot)
        }
        .frame(width: size.width, height: size.height)
    }

    /// Comes in with its turn, is turned all around, and then what is special about it: taken apart, and each handle.
    func film(_ model: Model) throws {
        let still = Viewpoint(yaw: model.view.yaw, pitch: model.view.pitch), rate = 30.0
        var number = 0
        func add(_ view: Viewpoint, _ pose: ModelPose = .rest) throws {
            try save(sheet(try renderer.image(of: model, from: view, pose: pose, size: Self.paper), Self.paper), as: String(format: "%@-%04d", Self.file(model), number))
            number += 1
        }
        let arrival = Turning(still, at: 0, isStill: false)
        for frame in 0 ..< Int((Turning.arrival + 0.4) * rate) { try add(arrival.view(at: Double(frame) / rate)) }
        for frame in 0 ..< 150 {
            let part = Double(frame) / 150
            try add(Viewpoint(yaw: still.yaw - part * 360, pitch: still.pitch + 14 * sin(part * 2 * .pi)))
        }
        for pose in model.handles.map({ ModelPose(handles: [$0: 1]) }) + [ModelPose(apart: 1)] {
            let there = arrival.posed(pose, at: 10), back = there.posed(.rest, at: 12)
            for frame in 0 ..< 90 {
                let time = 10 + Double(frame) / rate
                try add(still, (time < 12 ? there : back).pose(at: time))
            }
        }
    }

    static func file(_ model: Model) -> String { model.name.lowercased().replacingOccurrences(of: " ", with: "-") }

    func draw(_ model: Model) throws {
        let name = Self.file(model)
        for side in Self.sides { try save(try image(model, turned: side.turn, raised: side.pitch, Self.paper), as: "\(name)-\(side.name)") }
        let turns = try (0 ..< 12).map { try image(model, turned: Double($0) * 30, Self.small) }
        try save(grid(turns, across: 4), as: "\(name)-turning")
        try save(try image(model, pose: ModelPose(apart: 1), Self.paper), as: "\(name)-apart")
        for handle in model.handles { try save(try image(model, pose: ModelPose(handles: [handle: 1]), Self.paper), as: "\(name)-\(handle)") }
        let named = Dictionary(grouping: model.parts.filter { !$0.name.isEmpty }, by: \.name).compactMapValues { $0[$0.count / 2] }
        let parts = model.parts.filter { named[$0.name]?.id == $0.id }.prefix(12)
        try save(grid(try parts.map { try self.named(model, $0.id, Self.small) }, across: 4), as: "\(name)-names")
    }

    private func grid(_ pictures: [some View], across: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stride(from: 0, to: pictures.count, by: across)), id: \.self) { row in
                HStack(spacing: 0) { ForEach(row ..< min(row + across, pictures.count), id: \.self) { pictures[$0] } }
            }
        }
        .background(CanvasTheme.light.paper.color)
    }
}

/// Turns each model once around and says how long a frame takes on this Mac.
@MainActor
private func time(_ models: [Model], with renderer: ModelRenderer) throws {
    let clock = ContinuousClock(), frames = 120
    for model in models {
        let turning = try renderer.times(of: model, frames: frames, size: CGSize(width: 620, height: 460), scale: 2, by: clock)
        let first = model.parts[0].id, click = clock.measure { _ = model.name(of: first, from: model.view, size: CGSize(width: 620, height: 460)) }
        print("\(model.name): \(model.faces) faces, \(turning.mac) on the Mac's processor and \(turning.whole) in all for each frame, \(click) for a name")
    }
}

private final class Closing: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
}

/// A window with one model, for whoever wants to turn it by hand.
@MainActor
private func show(_ model: Model, with renderer: ModelRenderer) {
    let app = NSApplication.shared, theme = CanvasTheme.light, closing = Closing()
    app.delegate = closing
    app.setActivationPolicy(.regular)
    let sheet = ZStack {
        LinearGradient(colors: [theme.paper.color, theme.paperShade.color], startPoint: .topLeading, endPoint: .bottomTrailing)
        ModelSheet(ModelDesk(model), renderer: renderer)
    }
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 760, height: 560), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.title = model.name
    window.contentView = NSHostingView(rootView: sheet)
    window.center()
    window.makeKeyAndOrderFront(nil)
    app.activate()
    withExtendedLifetime(closing) { app.run() }
}

@main
@MainActor
enum ModelShots {
    static func main() throws {
        setbuf(stdout, nil)
        let given = Array(CommandLine.arguments.dropFirst()), option = given.first { $0.hasPrefix("--") }, words = given.filter { !$0.hasPrefix("--") }
        let needsFolder = option == nil || option == "--film", name = needsFolder ? words.dropFirst().first : words.first
        let models = ModelBook.all.filter { model in name.map { model.name.localizedCaseInsensitiveContains($0) } ?? true }
        guard !given.isEmpty, !needsFolder || !words.isEmpty, let first = models.first else {
            return print("usage: ModelShots [--film] <folder> [<name>] | --time | --window [<name>]")
        }
        let renderer = try ModelRenderer()
        if option == "--time" { return try time(models, with: renderer) }
        if option == "--window" { return show(first, with: renderer) }
        let folder = URL(filePath: words[0], directoryHint: .isDirectory), shots = Shots(folder: folder, renderer: renderer)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for model in models {
            if option == "--film" { try shots.film(model) } else { try shots.draw(model) }
            print("\(model.name): \(model.faces) faces")
        }
    }
}
