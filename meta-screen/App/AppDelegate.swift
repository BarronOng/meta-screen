import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menubarController: MenubarController?
    private var hotkeyController: HotkeyController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        
        // 请求通知权限
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error = error {
                print("Failed to request notification authorization: \(error)")
            }
        }
        
        let menubar = MenubarController()
        menubarController = menubar
        hotkeyController = HotkeyController(handler: { [weak menubar] in
            menubar?.startCapture()
        })
        hotkeyController?.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        menubarController?.shutdown()
        hotkeyController?.stop()
    }
}
