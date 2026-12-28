import SwiftUI

/// A setting with its name in front. All of them begin at one line and end at the margin.
struct SettingRow<Content: View>: View {
    /// Room for "Microphone".
    private static var nameWidth: CGFloat { 74 }

    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) {
            Text(title).frame(width: Self.nameWidth, alignment: .leading).accessibilityHidden(true)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
