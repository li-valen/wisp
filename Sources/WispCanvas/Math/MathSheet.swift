import CoreGraphics

/// The sheet of paper under a board of math, cut to what is on it the way the engine cuts its own.
struct MathSheet {
    let size: CGSize
    /// Moves the content to the top left corner of the sheet, or to the middle of its width.
    let leading: CGPoint
    let centered: CGPoint

    /// Nil when there is nothing on the board. `room` is the size that the board was laid out in.
    init?(content: CGRect, title: String, room: CGSize) {
        guard !content.isNull, content.width > 0, content.height > 0 else { return nil }
        let (page, margin) = (Page(size: room, title: title), Page.margin(for: room))
        let titleWidth = InkTextSizes.shared.size(of: title, in: .title, width: .greatestFiniteMagnitude).width
        size = CGSize(
            width: min(room.width, (max(content.width, titleWidth) + margin * 2).rounded(.up)),
            height: min(room.height, (page.area.minY + content.height + margin).rounded(.up))
        )
        leading = CGPoint(x: margin - content.minX, y: page.area.minY - content.minY)
        centered = CGPoint(x: (size.width - content.width) / 2 - content.minX, y: leading.y)
    }

    /// The engine's own board with nothing on it but the title, for the paper and the underline that every board has.
    static func paper(title: String, size: CGSize, room: CGSize) -> LaidOutBoard {
        let label = Page(size: room, title: title).title.map { label in
            LaidOutBoard.Label(text: label.text, frame: CGRect(
                origin: label.frame.origin, size: CGSize(width: max(size.width - label.frame.minX * 2, 0), height: label.frame.height)
            ))
        }
        return LaidOutBoard(kind: .flow, size: size, scale: 1, title: label, drawing: Drawing(), focusedID: nil)
    }
}
