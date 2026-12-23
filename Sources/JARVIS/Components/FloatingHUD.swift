import SwiftUI

struct HUDCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .windowArrangement) {
            Button("Open J.A.R.V.I.S.") { openWindow(id: "main") }
                .keyboardShortcut("j", modifiers: [.command, .shift])
        }
    }
}
