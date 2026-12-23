import AppKit

/// Shown in the menu bar whenever the room or Mac sound listener is on, even if JARVIS is hidden.
@MainActor
final class HearingLight: NSObject {
    enum State { case off, listening, paused }
    var onPress: (() -> Void)?
    private var item: NSStatusItem?

    func show(_ state: State) {
        guard state != .off else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        if item == nil {
            let created = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            created.button?.target = self
            created.button?.action = #selector(pressed)
            item = created
        }
        let text = state == .paused ? "JARVIS is not listening to sounds. Click to resume." : "JARVIS is listening to sounds. Click to pause."
        item?.button?.image = NSImage(systemSymbolName: state == .paused ? "ear.trianglebadge.exclamationmark" : "ear.fill", accessibilityDescription: text)
        item?.button?.toolTip = text
    }

    @objc private func pressed() { onPress?() }
}
