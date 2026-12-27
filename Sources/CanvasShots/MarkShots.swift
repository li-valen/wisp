import SwiftUI
import WispCanvas

extension Shots {
    func marks() throws {
        for (name, window, marks) in [
            ("marks-light", AnyView(FakeLightWindow()), MarkFixture.light), ("marks-dark", AnyView(FakeDarkWindow()), MarkFixture.dark),
        ] {
            // The marks get a layer of their own over a picture of the app, as they do on a real screen.
            let picture = try Self.image(of: window, name)
            try save(ZStack {
                Image(decorative: picture, scale: 2)
                MarksView(marks: marks, size: MarkFixture.size, texture: ScreenTexture(picture, size: MarkFixture.size), progress: 1)
            }, as: name)
        }
    }

    func contact() throws {}
}
