import AppKit

final class HotkeyController {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let handler: () -> Void

    // Fixed hotkey for prototype: Command + Shift + 2
    private let keyCode: UInt16 = 19
    private let requiredFlags: NSEvent.ModifierFlags = [.command, .shift]

    init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    func start() {
        stop()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            if self.matches(event) {
                self.handler()
                return nil
            }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return }
            if self.matches(event) {
                self.handler()
            }
        }
    }

    func stop() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }

    private func matches(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return event.keyCode == keyCode && flags.contains(requiredFlags)
    }
}
