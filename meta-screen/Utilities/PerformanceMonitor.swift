import Foundation
import os.log

/// 性能监控和调试工具
final class PerformanceMonitor {
    static let shared = PerformanceMonitor()
    
    private let logger = Logger(subsystem: "com.metascreen.app", category: "Performance")
    private var operations: [String: Date] = [:]
    private let queue = DispatchQueue(label: "com.metascreen.performance", attributes: .concurrent)
    
    private init() {}
    
    /// 开始监控某个操作
    func startOperation(_ name: String) {
        queue.async(flags: .barrier) {
            self.operations[name] = Date()
            self.logger.info("▶️ Started: \(name)")
        }
    }
    
    /// 结束监控某个操作
    func endOperation(_ name: String) {
        queue.async(flags: .barrier) {
            guard let startTime = self.operations[name] else {
                self.logger.warning("⚠️ No start time found for: \(name)")
                return
            }
            
            let duration = Date().timeIntervalSince(startTime)
            self.operations.removeValue(forKey: name)
            
            if duration > 1.0 {
                self.logger.warning("⏱ Completed (SLOW): \(name) - \(String(format: "%.2f", duration))s")
            } else {
                self.logger.info("✅ Completed: \(name) - \(String(format: "%.3f", duration))s")
            }
        }
    }
    
    /// 记录内存使用情况
    func logMemoryUsage(_ context: String = "") {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_,
                         task_flavor_t(MACH_TASK_BASIC_INFO),
                         $0,
                         &count)
            }
        }
        
        if kerr == KERN_SUCCESS {
            let usedMemoryMB = Double(info.resident_size) / 1024.0 / 1024.0
            logger.info("💾 Memory usage\(context.isEmpty ? "" : " [\(context)]"): \(String(format: "%.2f", usedMemoryMB)) MB")
            
            if usedMemoryMB > 500 {
                logger.warning("⚠️ High memory usage detected: \(String(format: "%.2f", usedMemoryMB)) MB")
            }
        }
    }
    
    /// 检测主线程阻塞
    func detectMainThreadBlocking(threshold: TimeInterval = 0.1, operation: () -> Void) {
        let startTime = Date()
        operation()
        let duration = Date().timeIntervalSince(startTime)
        
        if duration > threshold {
            logger.warning("🚫 Main thread blocked for \(String(format: "%.3f", duration))s")
        }
    }
    
    /// 监控异步任务
    func monitorAsync<T>(_ name: String, operation: @escaping () async throws -> T) async rethrows -> T {
        startOperation(name)
        defer { endOperation(name) }
        return try await operation()
    }
}

/// 便捷的性能监控包装器
@propertyWrapper
struct Monitored {
    private let name: String
    private let monitor = PerformanceMonitor.shared
    
    var wrappedValue: () -> Void {
        didSet {
            monitor.startOperation(name)
        }
    }
    
    init(wrappedValue: @escaping () -> Void, _ name: String) {
        self.name = name
        self.wrappedValue = wrappedValue
    }
}

/// 主线程断言
func assertMainThread(file: String = #file, line: Int = #line) {
    assert(Thread.isMainThread, "❌ Must be called on main thread [\(file):\(line)]")
}

/// 后台线程断言
func assertBackgroundThread(file: String = #file, line: Int = #line) {
    assert(!Thread.isMainThread, "❌ Must be called on background thread [\(file):\(line)]")
}
