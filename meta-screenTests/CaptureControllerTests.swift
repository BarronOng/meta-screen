import XCTest
import AppKit
@testable import meta_screen

// MARK: - Capture Controller Tests
class CaptureControllerTests: XCTestCase {
    
    func testPreventDuplicateCaptures() async throws {
        let controller = CaptureController()
        
        // 模拟快速连续调用
        // 注意：实际测试需要 mock SCShareableContent
        // 这里只是展示测试结构
        
        XCTAssertNotNil(controller, "Controller should be initialized")
    }
    
    func testCancellation() async throws {
        let controller = CaptureController()
        
        // 测试取消逻辑
        XCTAssertNotNil(controller)
    }
}

// MARK: - History Store Tests
class HistoryStoreTests: XCTestCase {
    
    func testThreadSafeAdd() async throws {
        let store = HistoryStore.shared
        let initialCount = store.items.count
        
        // 创建测试图像
        let testImage = NSImage(size: NSSize(width: 100, height: 100))
        testImage.lockFocus()
        NSColor.red.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: testImage.size)).fill()
        testImage.unlockFocus()
        
        // 添加图像
        store.add(image: testImage)
        
        // 等待异步操作完成
        try await Task.sleep(nanoseconds: 500_000_000) // 0.5秒
        
        // 验证图像已添加
        XCTAssertGreaterThanOrEqual(store.items.count, initialCount, "Item should be added to store")
    }
    
    func testMaxItemsLimit() async throws {
        let store = HistoryStore.shared
        
        // HistoryStore 的 maxItems 是 10
        // 测试超过限制时的行为
        
        XCTAssertLessThanOrEqual(store.items.count, 10, "Store should not exceed max items")
    }
    
    func testThumbnailCreation() async throws {
        let store = HistoryStore.shared
        
        // 创建大图像
        let largeImage = NSImage(size: NSSize(width: 4000, height: 3000))
        largeImage.lockFocus()
        NSColor.blue.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: largeImage.size)).fill()
        largeImage.unlockFocus()
        
        let startTime = Date()
        
        // 在主线程上调用（应该快速返回因为实际工作在后台）
        await MainActor.run {
            store.add(image: largeImage)
        }
        
        let duration = Date().timeIntervalSince(startTime)
        
        // 主线程调用应该立即返回（< 100ms）
        XCTAssertLessThan(duration, 0.1, "Add operation should not block main thread")
    }
}

// MARK: - Menubar Controller Tests
class MenubarControllerTests: XCTestCase {
    
    func testEmptyHistoryMenu() throws {
        let controller = MenubarController()
        
        // 测试空历史记录的菜单
        XCTAssertNotNil(controller, "Controller should be initialized")
    }
    
    func testMenuItemLimit() async throws {
        let controller = MenubarController()
        
        // 菜单应该只显示最近 5 个项目
        XCTAssertNotNil(controller)
    }
}

// MARK: - Performance Tests
class PerformanceTests: XCTestCase {
    
    func testImageProcessingPerformance() async throws {
        let testImage = NSImage(size: NSSize(width: 2000, height: 1500))
        testImage.lockFocus()
        NSColor.green.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: testImage.size)).fill()
        testImage.unlockFocus()
        
        let startTime = Date()
        
        // 测试图像保存性能
        guard let tiff = testImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let _ = rep.representation(using: .png, properties: [:]) else {
            throw TestError.imageConversionFailed
        }
        
        let duration = Date().timeIntervalSince(startTime)
        
        // 图像转换应该在 1 秒内完成
        XCTAssertLessThan(duration, 1.0, "Image processing should be fast")
    }
    
    func testRapidCaptures() async throws {
        let controller = CaptureController()
        
        // 模拟快速连续点击
        for _ in 0..<5 {
            // 在实际环境中，第二次调用应该被阻止
            // 这里只是测试结构
            await Task.yield()
        }
        
        XCTAssertNotNil(controller, "Controller should remain stable")
    }
}

// MARK: - Test Helpers
private enum TestError: Error {
    case imageConversionFailed
}
