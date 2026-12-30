import SwiftUI

/// One line in the panel once there is a newer Wisp.
struct UpdateNotice: View {
    @ObservedObject var updates: Updates

    var body: some View {
        if let newer = updates.newer {
            HStack {
                Text("Wisp \(newer.description) is ready")
                Spacer()
                Button("Download") { updates.openPage() }.buttonStyle(PillStyle(seed: "Download"))
            }
        }
    }
}
