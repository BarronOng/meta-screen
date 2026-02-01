import AppKit

final class MenubarController {
    private let statusItem: NSStatusItem
    private let captureController = CaptureController()
    private let menu: NSMenu
    private let historyStore = HistoryStore.shared

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()
        
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "scissors", accessibilityDescription: "Capture")
            button.action = #selector(handleStatusItemClick)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    func startCapture() {
        captureController.startCapture()
    }

    func shutdown() {
        captureController.shutdown()
    }

    @objc private func handleStatusItemClick() {
        guard let event = NSApp.currentEvent else {
            startCapture()
            return
        }

        let isContextClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
        if isContextClick {
            rebuildMenu()
            if let button = statusItem.button {
                NSMenu.popUpContextMenu(menu, with: event, for: button)
            }
        } else {
            startCapture()
        }
    }

    @objc private func handleCaptureMenu() {
        startCapture()
    }

    @objc private func handleQuit() {
        NSApp.terminate(nil)
    }

    @objc private func handleOpenHistory(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? HistoryItem else { return }
        let pinned = PinnedWindowController(image: item.image)
        pinned.show()
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        
        // Capture 菜单项
        let captureItem = NSMenuItem(title: "Capture", action: #selector(handleCaptureMenu), keyEquivalent: "c")
        captureItem.target = self
        menu.addItem(captureItem)

        // Recent 子菜单
        let recentMenu = NSMenu()
        if historyStore.items.isEmpty {
            let emptyItem = NSMenuItem(title: "No recent captures", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            recentMenu.addItem(emptyItem)
        } else {
            // 限制显示的数量，避免过多图像导致卡顿
            let displayItems = Array(historyStore.items.prefix(5))
            for item in displayItems {
                let title = item.title
                let menuItem = NSMenuItem(title: title, action: #selector(handleOpenHistory), keyEquivalent: "")
                menuItem.target = self
                menuItem.representedObject = item
                
                // 直接使用缩略图，不再进行 copy 操作
                let thumb = item.thumbnail
                thumb.size = NSSize(width: 18, height: 18)
                menuItem.image = thumb
                recentMenu.addItem(menuItem)
            }
        }
        let recentItem = NSMenuItem(title: "Recent", action: nil, keyEquivalent: "")
        recentItem.submenu = recentMenu
        menu.addItem(recentItem)
        
        // 分隔线
        menu.addItem(NSMenuItem.separator())
        
        // Quit 菜单项
        let quitItem = NSMenuItem(title: "Quit", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }
}
