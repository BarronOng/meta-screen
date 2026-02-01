import AppKit
import ScreenCaptureKit
import UserNotifications

final class CaptureController {
    private let overlayManager = OverlayManager()
    private let historyStore = HistoryStore.shared
    private var isCapturing = false
    private var currentCaptureTask: Task<Void, Never>?
    
    // 持有所有打开的 PinnedWindow，避免被过早释放
    private var pinnedWindows: [PinnedWindowController] = []

    func startCapture() {
        // 防止重复调用
        guard !isCapturing else {
            print("Capture already in progress")
            return
        }
        
        guard ensureScreenCaptureAccess() else { return }
        
        isCapturing = true
        overlayManager.beginCapture(
            onSelection: { [weak self] rectInScreen in
                self?.handleSelection(rectInScreen)
            },
            onCancel: { [weak self] in
                self?.closeOverlays()
                self?.isCapturing = false
            },
            onCopy: { [weak self] rectInScreen, items in
                self?.handleCopy(rect: rectInScreen, items: items)
            },
            onSave: { [weak self] rectInScreen, items in
                self?.handleSave(rect: rectInScreen, items: items)
            },
            onPin: { [weak self] rectInScreen, items in
                self?.handlePin(rect: rectInScreen, items: items)
            }
        )
    }

    private func handleSelection(_ rectInScreen: CGRect) {
        // 不再自动截图，只是保持选择状态
        #if DEBUG
        print("[CaptureController] Selection made: \(rectInScreen)")
        #endif
    }
    
    private func handleCopy(rect: CGRect, items: [SelectionDrawingItem]) {
        Task { [weak self] in
            await self?.captureAndCopy(rect: rect, items: items)
            // Copy 后关闭 overlay，退出截图模式
            await MainActor.run {
                self?.closeOverlays()
                self?.isCapturing = false
            }
        }
    }
    
    private func handleSave(rect: CGRect, items: [SelectionDrawingItem]) {
        print("[CaptureController] handleSave called with rect: \(rect), items: \(items.count)")
        Task { [weak self] in
            await self?.captureAndSave(rect: rect, items: items)
            await MainActor.run {
                self?.closeOverlays()
                self?.isCapturing = false
            }
        }
    }
    
    private func handlePin(rect: CGRect, items: [SelectionDrawingItem]) {
        Task { [weak self] in
            await self?.captureAndPin(rect: rect, items: items)
        }
    }
    
    // MARK: - Capture Methods
    
    private func captureAndCopy(rect: CGRect, items: [SelectionDrawingItem]) async {
        let alignedRect = alignRectToBackingPixels(rect)
        guard let image = await captureRegion(rect: alignedRect) else { return }
        
        await MainActor.run {
            let output = self.renderCompositeImage(base: image, items: items, canvasSize: alignedRect.size)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            
            // 使用多种格式写入剪贴板，避免 NSSecureCoding 警告
            if let tiffData = output.tiffRepresentation {
                pasteboard.setData(tiffData, forType: .tiff)
                
                // 同时提供 PNG 格式
                if let bitmapRep = NSBitmapImageRep(data: tiffData),
                   let pngData = bitmapRep.representation(using: .png, properties: [:]) {
                    pasteboard.setData(pngData, forType: .png)
                }
            }
            
            print("[CaptureController] Image copied to clipboard")
            
            // 显示复制成功通知
            self.showSuccessNotification(filename: "截图已复制到剪贴板")
        }
    }
    
    private func captureAndSave(rect: CGRect, items: [SelectionDrawingItem]) async {
        print("[CaptureController] captureAndSave called with rect: \(rect)")
        
        let alignedRect = alignRectToBackingPixels(rect)
        guard let image = await captureRegion(rect: alignedRect) else {
            print("[CaptureController] captureRegion returned nil")
            return
        }
        
        print("[CaptureController] Image captured, size: \(image.size)")
        
        // 在主线程处理图像转换
        let output = await MainActor.run {
            self.renderCompositeImage(base: image, items: items, canvasSize: alignedRect.size)
        }
        
        print("[CaptureController] Composite image rendered, size: \(output.size)")
        
        guard let tiff = output.tiffRepresentation else {
            print("[CaptureController] Failed to get TIFF representation")
            await MainActor.run {
                self.showError(message: "图像转换失败 (TIFF)")
            }
            return
        }
        
        print("[CaptureController] TIFF representation created, size: \(tiff.count) bytes")
        
        guard let rep = NSBitmapImageRep(data: tiff) else {
            print("[CaptureController] Failed to create NSBitmapImageRep")
            await MainActor.run {
                self.showError(message: "图像转换失败 (BitmapRep)")
            }
            return
        }
        
        print("[CaptureController] NSBitmapImageRep created")
        
        guard let data = rep.representation(using: .png, properties: [:]) else {
            print("[CaptureController] Failed to get PNG representation")
            await MainActor.run {
                self.showError(message: "图像转换失败 (PNG)")
            }
            return
        }
        
        print("[CaptureController] PNG data created, size: \(data.count) bytes")
        
        // 必须在主线程创建和显示 NSSavePanel
        await MainActor.run {
            self.showSavePanelAndSave(data: data)
        }
    }
    
    @MainActor
    private func showSavePanelAndSave(data: Data) {
        let savePanel = NSSavePanel()
        savePanel.canCreateDirectories = true
        savePanel.showsTagField = false
        savePanel.nameFieldStringValue = generateFilename()
        savePanel.allowedContentTypes = [.png]
        savePanel.message = "选择截图保存位置"
        
        // 尝试默认到下载目录
        if let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            savePanel.directoryURL = downloadsURL
        }
        
        savePanel.begin { [weak self] response in
            guard let self = self else { return }
            guard response == .OK, let fileURL = savePanel.url else {
                print("[CaptureController] Save cancelled by user")
                return
            }
            
            do {
                try data.write(to: fileURL)
                print("[CaptureController] ✅ Image saved successfully to: \(fileURL.path)")
                
                // 显示成功通知
                self.showSuccessNotification(filename: fileURL.lastPathComponent)
                
                // 在 Finder 中显示文件
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                
            } catch {
                print("[CaptureController] ❌ Failed to save image: \(error)")
                self.showError(message: "保存失败: \(error.localizedDescription)")
            }
        }
    }
    
    private func showSuccessNotification(filename: String) {
        let content = UNMutableNotificationContent()
        content.title = "截图已保存"
        content.body = filename
        content.sound = .default
        
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("[CaptureController] Failed to show notification: \(error)")
            }
        }
    }
    
    private func generateFilename() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "Screenshot_\(dateFormatter.string(from: Date())).png"
    }

    private func captureAndPin(rect: CGRect, items: [SelectionDrawingItem]) async {
        let alignedRect = alignRectToBackingPixels(rect)
        guard let image = await captureRegion(rect: alignedRect) else {
            await MainActor.run {
                self.isCapturing = false
            }
            return
        }

        await MainActor.run {
            let output = self.renderCompositeImage(base: image, items: items, canvasSize: alignedRect.size)
            let pinned = PinnedWindowController(image: output, initialRect: alignedRect)
            pinned.onClose = { [weak self, weak pinned] in
                guard let self = self, let pinned = pinned else { return }
                self.pinnedWindows.removeAll { $0 === pinned }
            }
            self.pinnedWindows.append(pinned)
            pinned.show()

            self.closeOverlays()
            self.isCapturing = false
        }
    }
    
    private func captureRegion(rect: CGRect) async -> NSImage? {
        do {
            // 给窗口隐藏留一点时间
            try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
            
            return try await withTimeout(seconds: 10) {
                let alignedRect = self.alignRectToBackingPixels(rect)
                // Get available content
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                
                // Find the display that contains the rect
                guard let display = content.displays.first(where: { display in
                    display.frame.intersects(alignedRect)
                }) else {
                    await MainActor.run {
                        self.showError(message: "Could not find display for selected area")
                    }
                    return nil
                }
                
                // 获取屏幕的缩放因子（Retina 屏幕通常是 2.0）
                let scaleFactor = await MainActor.run {
                    NSScreen.screens.first(where: { screen in
                        screen.frame.intersects(alignedRect)
                    })?.backingScaleFactor ?? 1.0
                }
                
                // 获取需要排除的 overlay 窗口
                let overlayWindows = await MainActor.run {
                    self.overlayManager.getOverlayWindows()
                }
                
                // 使用 SCWindow 排除 overlay 窗口
                let excludedWindowIDs = overlayWindows.compactMap { window in
                    window.windowNumber > 0 ? CGWindowID(window.windowNumber) : nil
                }
                
                let excludedWindows = content.windows.filter { scWindow in
                    excludedWindowIDs.contains(scWindow.windowID)
                }
                
                // Convert the rect to display coordinates
                let contentFilter = SCContentFilter(display: display, excludingWindows: excludedWindows)
                
                // sourceRect 需要从 macOS 坐标系（左下角原点）转换为 display 坐标系（左上角原点）
                let relativeX = alignedRect.origin.x - display.frame.origin.x
                let relativeY = display.frame.height - (alignedRect.origin.y - display.frame.origin.y) - alignedRect.height
                
                let relativeRect = CGRect(
                    x: relativeX,
                    y: relativeY,
                    width: alignedRect.width,
                    height: alignedRect.height
                )
                
                // Configure screenshot - 使用物理像素尺寸
                let config = SCStreamConfiguration()
                config.width = Int(alignedRect.width * scaleFactor)
                config.height = Int(alignedRect.height * scaleFactor)
                config.sourceRect = relativeRect
                
                // Capture the screenshot
                let cgImage = try await SCScreenshotManager.captureImage(
                    contentFilter: contentFilter,
                    configuration: config
                )
                
                // Convert to NSImage
                return NSImage(cgImage: cgImage, size: alignedRect.size)
            }
        } catch is TimeoutError {
            print("[CaptureController] Screenshot capture timed out")
            await MainActor.run {
                self.showError(message: "Screenshot capture timed out. Please try again.")
            }
            return nil
        } catch {
            print("[CaptureController] Failed to capture screenshot: \(error)")
            await MainActor.run {
                self.showError(message: "Failed to capture screenshot: \(error.localizedDescription)")
            }
            return nil
        }
    }

    private func renderCompositeImage(base: NSImage, items: [SelectionDrawingItem], canvasSize: CGSize) -> NSImage {
        guard !items.isEmpty else { return base }

        let output = NSImage(size: base.size)
        output.lockFocus()
        base.draw(in: CGRect(origin: .zero, size: base.size))

        let scaleX = canvasSize.width > 0 ? base.size.width / canvasSize.width : 1
        let scaleY = canvasSize.height > 0 ? base.size.height / canvasSize.height : 1

        for item in items {
            let color = item.color
            color.setStroke()
            color.setFill()

            switch item.kind {
            case .stroke:
                let path = NSBezierPath()
                if let first = item.points.first {
                    path.move(to: CGPoint(x: first.x * scaleX, y: first.y * scaleY))
                    for point in item.points.dropFirst() {
                        path.line(to: CGPoint(x: point.x * scaleX, y: point.y * scaleY))
                    }
                }
                path.lineWidth = 2
                path.stroke()
            case .rectangle:
                let rect = CGRect(
                    x: item.rect.origin.x * scaleX,
                    y: item.rect.origin.y * scaleY,
                    width: item.rect.size.width * scaleX,
                    height: item.rect.size.height * scaleY
                )
                let path = NSBezierPath(rect: rect)
                path.lineWidth = 2
                path.stroke()
            case .ellipse:
                let rect = CGRect(
                    x: item.rect.origin.x * scaleX,
                    y: item.rect.origin.y * scaleY,
                    width: item.rect.size.width * scaleX,
                    height: item.rect.size.height * scaleY
                )
                let path = NSBezierPath(ovalIn: rect)
                path.lineWidth = 2
                path.stroke()
            case .text:
                let point = CGPoint(x: item.rect.origin.x * scaleX, y: item.rect.origin.y * scaleY)
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: item.fontSize * scaleX),
                    .foregroundColor: color
                ]
                NSString(string: item.text).draw(at: point, withAttributes: attributes)
            }
        }

        output.unlockFocus()
        return output
    }
    
    private func captureScreenshot(rect: CGRect) async {
        do {
            // 添加超时保护
            try await withTimeout(seconds: 10) {
                // 给窗口隐藏留一点时间
                try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
                let alignedRect = self.alignRectToBackingPixels(rect)
                
                // Get available content
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                
                // Find the display that contains the rect
                guard let display = content.displays.first(where: { display in
                    display.frame.intersects(alignedRect)
                }) else {
                    await MainActor.run {
                        self.showError(message: "Could not find display for selected area")
                    }
                    return
                }
                
                // 获取屏幕的缩放因子（Retina 屏幕通常是 2.0）
                let scaleFactor = await MainActor.run {
                    NSScreen.screens.first(where: { screen in
                        screen.frame.intersects(alignedRect)
                    })?.backingScaleFactor ?? 1.0
                }
                
                // 不使用额外的超采样，使用原生分辨率
                // 这样图片会和屏幕显示一样清晰且一样大
                let finalScaleFactor = scaleFactor
                
                // 获取需要排除的 overlay 窗口
                let overlayWindows = await MainActor.run {
                    self.overlayManager.getOverlayWindows()
                }
                
                // 使用 SCWindow 排除 overlay 窗口
                let excludedWindowIDs = overlayWindows.compactMap { window in
                    window.windowNumber > 0 ? CGWindowID(window.windowNumber) : nil
                }
                
                let excludedWindows = content.windows.filter { scWindow in
                    excludedWindowIDs.contains(scWindow.windowID)
                }
                
                // Convert the rect to display coordinates
                let contentFilter = SCContentFilter(display: display, excludingWindows: excludedWindows)
                
                // sourceRect 需要从 macOS 坐标系（左下角原点）转换为 display 坐标系（左上角原点）
                // macOS: y 轴向上，display: y 轴向下
                let relativeX = alignedRect.origin.x - display.frame.origin.x
                let relativeY = display.frame.height - (alignedRect.origin.y - display.frame.origin.y) - alignedRect.height
                
                let relativeRect = CGRect(
                    x: relativeX,
                    y: relativeY,
                    width: alignedRect.width,
                    height: alignedRect.height
                )
                
                // Configure screenshot - 使用提高后的分辨率
                let config = SCStreamConfiguration()
                config.width = Int(alignedRect.width * finalScaleFactor)
                config.height = Int(alignedRect.height * finalScaleFactor)
                config.sourceRect = relativeRect  // 使用转换后的坐标
                
                #if DEBUG
                print("[CaptureController] Capture config:")
                print("  - screen rect: \(rect)")
                print("  - display frame: \(display.frame)")
                print("  - relative rect (flipped): \(relativeRect)")
                print("  - scaleFactor: \(scaleFactor)")
                print("  - capture size: \(config.width) x \(config.height)")
                #endif
                
                // Capture the screenshot
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: contentFilter,
                    configuration: config
                )
                
                #if DEBUG
                print("[CaptureController] Captured image:")
                print("  - width: \(image.width), height: \(image.height)")
                #endif
                
                // Convert to NSImage on main thread to avoid AppKit threading issues
                // 使用逻辑点尺寸作为 NSImage 的 size，这样可以正确显示
                let nsImage = await MainActor.run {
                    NSImage(cgImage: image, size: rect.size)
                }
                
                // Add to history
                await MainActor.run {
                    self.historyStore.add(image: nsImage)
                }
                
                // Update UI on main actor - 先显示窗口
                await MainActor.run {
                    #if DEBUG
                    print("[CaptureController] Creating window for rect: \(rect)")
                    print("[CaptureController] Image size: \(nsImage.size)")
                    #endif
                    
                    let pinned = PinnedWindowController(image: nsImage, initialRect: alignedRect)
                    
                    // 设置关闭回调，从数组中移除
                    pinned.onClose = { [weak self, weak pinned] in
                        guard let self = self, let pinned = pinned else { return }
                        self.pinnedWindows.removeAll { $0 === pinned }
                    }
                    
                    // 持有强引用，避免被过早释放
                    self.pinnedWindows.append(pinned)
                    pinned.show()
                }
            }
        } catch is TimeoutError {
            print("Screenshot capture timed out")
            await MainActor.run {
                self.showError(message: "Screenshot capture timed out. Please try again.")
            }
        } catch {
            print("Failed to capture screenshot: \(error)")
            await MainActor.run {
                self.showError(message: "Failed to capture screenshot: \(error.localizedDescription)")
            }
        }
    }
    
    private func showError(message: String) {
        let alert = NSAlert()
        alert.messageText = "Capture Error"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    // 超时辅助函数
    private func withTimeout<T>(seconds: TimeInterval, operation: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw TimeoutError()
            }
            
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }
    
    private func closeOverlays() {
        overlayManager.endCapture()
    }

    func shutdown() {
        overlayManager.shutdown()
    }

    private func ensureScreenCaptureAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        let granted = CGRequestScreenCaptureAccess()
        if !granted {
            let alert = NSAlert()
            alert.messageText = "Screen Recording Permission Needed"
            alert.informativeText = "Enable Screen Recording for Meta Screen in System Settings to capture screenshots."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
        return granted
    }

    private func alignRectToBackingPixels(_ rect: CGRect) -> CGRect {
        let scale = NSScreen.screens.first(where: { $0.frame.intersects(rect) })?.backingScaleFactor ?? 1.0
        let minX = floor(rect.minX * scale) / scale
        let minY = floor(rect.minY * scale) / scale
        let maxX = ceil(rect.maxX * scale) / scale
        let maxY = ceil(rect.maxY * scale) / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

private struct TimeoutError: Error {}
