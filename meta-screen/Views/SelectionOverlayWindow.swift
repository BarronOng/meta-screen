import AppKit

final class SelectionOverlayWindow {
    private let _window: NSWindow
    private let selectionView: SelectionView
    
    var window: NSWindow { _window }

    init(
        screen: NSScreen,
        onSelection: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void,
        onCopy: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onSave: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onPin: @escaping (CGRect, [SelectionDrawingItem]) -> Void
    ) {
        selectionView = SelectionView(screenFrame: screen.frame, onSelection: onSelection, onCancel: onCancel)
        selectionView.onCopy = onCopy
        selectionView.onSave = onSave
        selectionView.onPin = onPin
        
        // Create a custom NSWindow subclass inline
        let overlayWindow = OverlayWindow(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        
        overlayWindow.isOpaque = false
        overlayWindow.backgroundColor = NSColor.clear  // 改为透明，遮罩由 SelectionView 绘制
        overlayWindow.level = .screenSaver
        overlayWindow.ignoresMouseEvents = false
        overlayWindow.hasShadow = false
        overlayWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        overlayWindow.contentView = selectionView
        
        self._window = overlayWindow
    }

    func show() {
        _window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Defer making first responder to avoid layout recursion
        DispatchQueue.main.async { [weak _window, selectionView] in
            _window?.makeFirstResponder(selectionView)
        }
    }
    
    func close() {
        _window.close()
    }

    func hide() {
        _window.orderOut(nil)
    }

    func updateHandlers(
        onSelection: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void,
        onCopy: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onSave: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onPin: @escaping (CGRect, [SelectionDrawingItem]) -> Void
    ) {
        selectionView.updateHandlers(onSelection: onSelection, onCancel: onCancel)
        selectionView.onCopy = onCopy
        selectionView.onSave = onSave
        selectionView.onPin = onPin
    }
    
    func reset() {
        selectionView.reset()
    }
}

// Simple NSWindow subclass to enable key/main window behavior
private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
