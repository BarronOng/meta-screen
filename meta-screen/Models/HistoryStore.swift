import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers

final class HistoryItem: NSObject {
    let id: UUID
    let image: NSImage
    let thumbnail: NSImage
    let date: Date
    let imageURL: URL
    let thumbnailURL: URL

    init(id: UUID, image: NSImage, thumbnail: NSImage, date: Date, imageURL: URL, thumbnailURL: URL) {
        self.id = id
        self.image = image
        self.thumbnail = thumbnail
        self.date = date
        self.imageURL = imageURL
        self.thumbnailURL = thumbnailURL
    }

    var title: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return "Capture \(formatter.string(from: date))"
    }
}

final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var items: [HistoryItem] = []
    private let maxItems = 10

    private let fileManager = FileManager.default
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private var historyFolderURL: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Meta Screen", isDirectory: true)
            .appendingPathComponent("History", isDirectory: true)
    }

    private var manifestURL: URL {
        historyFolderURL.appendingPathComponent("history.json")
    }

    init() {
        encoder.outputFormatting = [.prettyPrinted]
        loadFromDisk()
    }

    func add(image: NSImage) {
        // 在后台线程执行耗时的图像操作
        PerformanceMonitor.shared.startOperation("add_history_item")
        PerformanceMonitor.shared.logMemoryUsage("before_add")

        let snapshot: ImageSnapshot?
        if Thread.isMainThread {
            snapshot = makeSnapshot(from: image)
        } else {
            snapshot = DispatchQueue.main.sync {
                makeSnapshot(from: image)
            }
        }

        guard let snapshot else {
            PerformanceMonitor.shared.endOperation("add_history_item")
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            self.ensureStorageFolder()
            let id = UUID()
            let date = Date()
            let imageURL = self.historyFolderURL.appendingPathComponent("\(id.uuidString).png")
            let thumbnailURL = self.historyFolderURL.appendingPathComponent("\(id.uuidString)-thumb.png")

            guard let imageData = Self.pngData(from: snapshot.cgImage),
                  let thumbCGImage = Self.makeThumbnailCGImage(from: snapshot.cgImage, maxDimension: 160),
                  let thumbData = Self.pngData(from: thumbCGImage) else {
                PerformanceMonitor.shared.endOperation("add_history_item")
                return
            }

            guard self.saveData(imageData, to: imageURL),
                  self.saveData(thumbData, to: thumbnailURL) else {
                PerformanceMonitor.shared.endOperation("add_history_item")
                return
            }

            let thumbSize = CGSize(width: CGFloat(thumbCGImage.width), height: CGFloat(thumbCGImage.height))

            // 回到主线程更新 UI
            DispatchQueue.main.async {
                let thumb = NSImage(cgImage: thumbCGImage, size: thumbSize)
                let item = HistoryItem(
                    id: id,
                    image: image,
                    thumbnail: thumb,
                    date: date,
                    imageURL: imageURL,
                    thumbnailURL: thumbnailURL
                )

                self.items.insert(item, at: 0)
                if self.items.count > self.maxItems {
                    let removed = Array(self.items.suffix(self.items.count - self.maxItems))
                    self.items.removeLast(self.items.count - self.maxItems)
                    // 在后台删除文件
                    DispatchQueue.global(qos: .utility).async {
                        removed.forEach { self.removeFiles(for: $0) }
                    }
                }
                self.saveManifest()

                PerformanceMonitor.shared.logMemoryUsage("after_add")
                PerformanceMonitor.shared.endOperation("add_history_item")
            }
        }
    }

    private func loadFromDisk() {
        ensureStorageFolder()
        guard let data = try? Data(contentsOf: manifestURL) else { return }
        guard let entries = try? decoder.decode([HistoryEntry].self, from: data) else { return }

        let loaded: [HistoryItem] = entries.compactMap { entry in
            let imageURL = historyFolderURL.appendingPathComponent(entry.imageFilename)
            let thumbURL = historyFolderURL.appendingPathComponent(entry.thumbnailFilename)
            guard let image = NSImage(contentsOf: imageURL),
                  let thumb = NSImage(contentsOf: thumbURL) else { return nil }
            return HistoryItem(
                id: entry.id,
                image: image,
                thumbnail: thumb,
                date: entry.date,
                imageURL: imageURL,
                thumbnailURL: thumbURL
            )
        }

        let sorted = loaded.sorted(by: { $0.date > $1.date })
        if sorted.count > maxItems {
            let kept = Array(sorted.prefix(maxItems))
            let removed = sorted.dropFirst(maxItems)
            removed.forEach { removeFiles(for: $0) }
            items = kept
            saveManifest()
        } else {
            items = sorted
        }
    }

    private func saveManifest() {
        let entries = items.map {
            HistoryEntry(
                id: $0.id,
                date: $0.date,
                imageFilename: $0.imageURL.lastPathComponent,
                thumbnailFilename: $0.thumbnailURL.lastPathComponent
            )
        }
        guard let data = try? encoder.encode(entries) else { return }
        try? data.write(to: manifestURL)
    }

    private func ensureStorageFolder() {
        if !fileManager.fileExists(atPath: historyFolderURL.path) {
            try? fileManager.createDirectory(at: historyFolderURL, withIntermediateDirectories: true)
        }
    }

    private func saveData(_ data: Data, to url: URL) -> Bool {
        do {
            try data.write(to: url)
            return true
        } catch {
            return false
        }
    }

    private func makeSnapshot(from image: NSImage) -> ImageSnapshot? {
        var proposedRect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            return nil
        }
        return ImageSnapshot(cgImage: cgImage)
    }

    private static func makeThumbnailCGImage(from image: CGImage, maxDimension: CGFloat) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        guard width > 0, height > 0 else { return nil }

        let scale = maxDimension / max(width, height)
        let newSize = CGSize(width: max(1, width * scale), height: max(1, height * scale))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let context = CGContext(
            data: nil,
            width: Int(newSize.width),
            height: Int(newSize.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: newSize))
        return context.makeImage()
    }

    private static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private func removeFiles(for item: HistoryItem) {
        try? fileManager.removeItem(at: item.imageURL)
        try? fileManager.removeItem(at: item.thumbnailURL)
    }
}

private struct HistoryEntry: Codable {
    let id: UUID
    let date: Date
    let imageFilename: String
    let thumbnailFilename: String
}

private struct ImageSnapshot {
    let cgImage: CGImage
}
