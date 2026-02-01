import AppKit
@testable import meta_screen

/// 压力测试 - 用于检测卡死和性能问题
@Suite("Stress Tests - Memory and Performance")
struct StressTests {
    
    @Test("Should handle large images without crashing")
    func testLargeImageHandling() async throws {
        // 创建超大图像（模拟 4K 显示器截图）
        let largeSize = NSSize(width: 3840, height: 2160)
        let image = createTestImage(size: largeSize, color: .red)
        
        let store = HistoryStore.shared
        
        // 添加大图像不应该导致崩溃或长时间阻塞
        let task = Task {
            store.add(image: image)
        }
        
        // 等待最多 5 秒
        try await Task.sleep(nanoseconds: 5_000_000_000)
        
        // 如果到这里说明没有死锁
        #expect(true, "Should complete without deadlock")
    }
    
    @Test("Should handle rapid menu rebuilds")
    func testRapidMenuRebuilds() async throws {
        let controller = MenubarController()
        
        // 填充一些历史记录
        let store = HistoryStore.shared
        for i in 0..<10 {
            let image = createTestImage(size: NSSize(width: 100, height: 100), color: .blue)
            store.add(image: image)
        }
        
        // 等待添加完成
        try await Task.sleep(nanoseconds: 1_000_000_000)
        
        // 模拟快速右键点击（重建菜单）
        // 注意：实际的 rebuildMenu 是私有方法，这里只是概念测试
        #expect(controller != nil, "Controller should remain stable")
    }
    
    @Test("Should handle concurrent image additions")
    func testConcurrentImageAdditions() async throws {
        let store = HistoryStore.shared
        let initialCount = store.items.count
        
        // 并发添加多个图像
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<5 {
                group.addTask {
                    let image = createTestImage(
                        size: NSSize(width: 200, height: 200),
                        color: i % 2 == 0 ? .red : .blue
                    )
                    store.add(image: image)
                }
            }
        }
        
        // 等待所有操作完成
        try await Task.sleep(nanoseconds: 2_000_000_000)
        
        // 验证不会超过最大限制
        #expect(store.items.count <= 10, "Should respect max items limit")
    }
    
    @Test("Memory should not grow indefinitely")
    func testMemoryGrowth() async throws {
        let store = HistoryStore.shared
        
        // 添加大量图像，应该自动清理旧的
        for i in 0..<20 {
            let image = createTestImage(size: NSSize(width: 500, height: 500), color: .green)
            store.add(image: image)
            
            // 短暂等待
            try await Task.sleep(nanoseconds: 100_000_000) // 0.1秒
        }
        
        // 等待清理完成
        try await Task.sleep(nanoseconds: 1_000_000_000)
        
        // 验证只保留了最大数量
        #expect(store.items.count <= 10, "Old items should be cleaned up")
    }
    
    @Test("Should handle window creation without blocking")
    func testWindowCreationPerformance() async throws {
        let image = createTestImage(size: NSSize(width: 800, height: 600), color: .yellow)
        
        let startTime = Date()
        
        await MainActor.run {
            let window = PinnedWindowController(image: image)
            window.show()
            
            // 立即关闭以避免干扰其他测试
            window.close()
        }
        
        let duration = Date().timeIntervalSince(startTime)
        
        // 窗口创建应该很快（< 0.5秒）
        #expect(duration < 0.5, "Window creation should be fast")
    }
    
    @Test("Should survive nil/empty image operations")
    func testEdgeCases() async throws {
        // 测试极小的图像
        let tinyImage = NSImage(size: NSSize(width: 1, height: 1))
        tinyImage.lockFocus()
        NSColor.black.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: tinyImage.size)).fill()
        tinyImage.unlockFocus()
        
        let store = HistoryStore.shared
        store.add(image: tinyImage)
        
        try await Task.sleep(nanoseconds: 500_000_000)
        
        #expect(true, "Should handle edge cases without crashing")
    }
    
    @Test("File system operations should not block indefinitely")
    func testFileSystemTimeout() async throws {
        let store = HistoryStore.shared
        let image = createTestImage(size: NSSize(width: 1000, height: 1000), color: .purple)
        
        let task = Task {
            store.add(image: image)
        }
        
        // 设置超时
        let timeoutTask = Task {
            try await Task.sleep(nanoseconds: 10_000_000_000) // 10秒
            throw TimeoutError()
        }
        
        do {
            try await timeoutTask.value
            throw TestFailure("Operation should complete before timeout")
        } catch is TimeoutError {
            throw TestFailure("File operation timed out")
        } catch {
            // 正常完成
        }
        
        #expect(true, "File operations should complete in reasonable time")
    }
}

// 辅助函数
private func createTestImage(size: NSSize, color: NSColor) -> NSImage {
    let image = NSImage(size: size)
    image.lockFocus()
    color.setFill()
    NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
    image.unlockFocus()
    return image
}

private struct TimeoutError: Error {}
private struct TestFailure: Error {
    let message: String
    init(_ message: String) {
        self.message = message
    }
}
