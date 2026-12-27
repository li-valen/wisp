/// What Claude is told about pictures: once in the system prompt, and with each picture.
public enum PicturePrompt {
    /// Goes at the end of the system prompt. The same for every question, so that one `claude` process fits all of them.
    public static let instructions = """
    # New pictures
    A message without a picture means that the screen still looks like its last one. A picture can also show only the \
    part of a screen that changed. The rest still looks as before. Such a part has a screen number of its own, and its \
    pixels count from its own top left corner, so always write that number after them: 40 20 s3, never just 40 20.
    """

    /// A whole screen, as in `ScreenCapture.label`. A screen that was plugged in later has a number higher than `count`.
    public static func label(number: Int, of count: Int, hasPointer: Bool) -> String {
        let name = number > count ? "Screen \(number)" : "Screen \(number) of \(count)"
        let position = count == 1 && number == 1 ? "The only screen" : name
        return hasPointer ? "\(position), with the mouse pointer on it" : position
    }

    public static func label(part number: Int, of screen: Int) -> String {
        "Screen \(number) (s\(number)), only the part of screen \(screen) that changed"
    }

    public static func label(overview number: Int, of screen: Int) -> String {
        "Screen \(number) (s\(number)), all of screen \(screen) made small, only to show what is where"
    }
}
