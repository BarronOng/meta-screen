import AppKit

final class OverlayManager {
    private var overlays: [SelectionOverlayWindow] = []
    private var screenSignature: [String] = []

    #if DEBUG
    private func log(_ message: String) {
        print("[OverlayManager] \(message)")
    }
    #endif

    func beginCapture(
        onSelection: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void,
        onCopy: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onSave: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onPin: @escaping (CGRect, [SelectionDrawingItem]) -> Void
    ) {
        #if DEBUG
        log("beginCapture")
        #endif
        rebuildIfNeeded(
            onSelection: onSelection,
            onCancel: onCancel,
            onCopy: onCopy,
            onSave: onSave,
            onPin: onPin
        )
        // 在显示前重置所有 overlay 的状态
        overlays.forEach { $0.reset() }
        overlays.forEach { $0.show() }
    }

    func endCapture() {
        #if DEBUG
        log("endCapture")
        #endif
        DispatchQueue.main.async { [overlays] in
            overlays.forEach { $0.hide() }
        }
    }
    
    func hideOverlays() {
        #if DEBUG
        log("hideOverlays")
        #endif
        if Thread.isMainThread {
            overlays.forEach { $0.hide() }
        } else {
            DispatchQueue.main.async { [overlays] in
                overlays.forEach { $0.hide() }
            }
        }
    }
    
    func getOverlayWindows() -> [NSWindow] {
        return overlays.compactMap { $0.window }
    }

    func shutdown() {
        #if DEBUG
        log("shutdown")
        #endif
        let closeBlock = { [weak self] in
            guard let self else { return }
            self.overlays.forEach { $0.close() }
            self.overlays.removeAll()
            self.screenSignature.removeAll()
        }

        if Thread.isMainThread {
            closeBlock()
        } else {
            DispatchQueue.main.sync(execute: closeBlock)
        }
    }

    private func rebuildIfNeeded(
        onSelection: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void,
        onCopy: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onSave: @escaping (CGRect, [SelectionDrawingItem]) -> Void,
        onPin: @escaping (CGRect, [SelectionDrawingItem]) -> Void
    ) {
        let screens = NSScreen.screens
        let signature = screens.map { screen in
            let frame = screen.frame
            return "\(screen.localizedName)-\(Int(frame.origin.x))-\(Int(frame.origin.y))-\(Int(frame.size.width))-\(Int(frame.size.height))"
        }

        if overlays.isEmpty || signature != screenSignature {
            #if DEBUG
            log("rebuild overlays (count: \(screens.count))")
            #endif
            overlays.forEach { $0.close() }
            overlays.removeAll()
            screenSignature = signature

            for screen in screens {
                let overlay = SelectionOverlayWindow(
                    screen: screen,
                    onSelection: onSelection,
                    onCancel: onCancel,
                    onCopy: onCopy,
                    onSave: onSave,
                    onPin: onPin
                )
                overlays.append(overlay)
            }
        } else {
            #if DEBUG
            log("reuse overlays (count: \(overlays.count))")
            #endif
            overlays.forEach {
                $0.updateHandlers(
                    onSelection: onSelection,
                    onCancel: onCancel,
                    onCopy: onCopy,
                    onSave: onSave,
                    onPin: onPin
                )
            }
        }
    }
}
