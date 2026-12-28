import SwiftUI
import WispCanvas

/// The notes over one screen, for a clear window that lets clicks through. They fade in once. After that nothing is drawn any more, and the
/// dark parts are plain colors, so a spotlight on a large screen takes no memory for them.
public struct ScreenNotesView: View {
    private static let arrival = 0.18

    private let sheet: ScreenSheet
    private let isStill: Bool
    private let start: Date?
    @State private var hasArrived = false

    /// - Parameters:
    ///   - isStill: Shows it at once, for a picture.
    ///   - start: When it is to come, if that is not now.
    public init(_ sheet: ScreenSheet, isStill: Bool = false, from start: Date? = nil) { (self.sheet, self.isStill, self.start) = (sheet, isStill, start) }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if let dimming = Dimming(sheet.lights, on: sheet.ground.bounds) {
                ForEach(Array(dimming.far.enumerated()), id: \.offset) { place(dimming.full.color, in: $1) }
                place(canvas(at: dimming.near, dimming.drawNear), in: dimming.near)
            }
            place(canvas(at: inked, sheet.drawNotes), in: inked)
        }
        .frame(width: sheet.ground.size.width, height: sheet.ground.size.height, alignment: .topLeading)
        .opacity(hasArrived || isStill ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: Self.arrival).delay(max(0, start?.timeIntervalSinceNow ?? 0))) { hasArrived = true } }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sheet.words)
    }

    /// Where the notes have ink, with their rims and shadows.
    private var inked: CGRect {
        sheet.zones.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -20, dy: -20).integral.intersection(sheet.ground.bounds)
    }

    private func place(_ content: some View, in frame: CGRect) -> some View {
        content.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }

    private func canvas(at frame: CGRect, _ draw: @escaping (CGContext) -> Void) -> some View {
        Canvas { context, _ in
            context.withCGContext { context in
                context.translateBy(x: -frame.minX, y: -frame.minY)
                draw(context)
            }
        }
    }
}
