import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class PinnedWindowController: NSWindowController, NSWindowDelegate {
    private let image: NSImage
    private let contentSize: CGSize
    private let pinnedCGImage: CGImage?
    var onClose: (() -> Void)?

    init(image: NSImage, initialRect: CGRect? = nil) {
        self.image = image
        self.contentSize = image.size
        var proposedRect = CGRect(origin: .zero, size: image.size)
        self.pinnedCGImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
        let view = PinnedView(image: image, cgImage: pinnedCGImage, contentSize: image.size)
        let hostingView = NSHostingView(rootView: view)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.isOpaque = false
        hostingView.layer?.masksToBounds = true

        // 先创建一个默认大小的窗口
        let window = ImagePinnedWindow(
            contentRect: CGRect(origin: .zero, size: image.size),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.hasShadow = true
        // 临时设置为比 screenSaver 更高的层级，显示后再降低
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1)
        window.contentView = hostingView
        window.contentAspectRatio = image.size
        super.init(window: window)
        window.delegate = self
        
        // 如果有初始位置，设置窗口的内容区域到该位置
        if let initialRect = initialRect {
            #if DEBUG
            print("[PinnedWindow] Initial rect: \(initialRect)")
            print("[PinnedWindow] Image size: \(image.size)")
            #endif
            
            // 使用选择区域的位置和图片大小创建内容区域
            let contentRect = CGRect(origin: initialRect.origin, size: image.size)
            
            // 计算包含标题栏的窗口 frame
            let frameRect = window.frameRect(forContentRect: contentRect)
            let alignedFrame = Self.alignFrameToBackingPixels(
                frameRect,
                screen: NSScreen.screens.first(where: { $0.frame.intersects(initialRect) }) ?? NSScreen.main
            )
            
            #if DEBUG
            print("[PinnedWindow] Content rect: \(contentRect)")
            print("[PinnedWindow] Frame rect: \(frameRect)")
            #endif
            
            window.setFrame(alignedFrame, display: false)
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show() {
        guard let window = window else { return }
        if let scale = window.screen?.backingScaleFactor {
            window.contentView?.layer?.contentsScale = scale
        }
        
        // 先以高层级显示，确保在 overlay 之上
        window.alphaValue = 0.0
        window.makeKeyAndOrderFront(nil)
        
        // 淡入动画，完成后降低窗口层级
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            window.animator().alphaValue = 1.0
        }, completionHandler: {
            // 动画完成后，将窗口层级降低到 floating
            window.level = .floating
        })
        
        NSApp.activate(ignoringOtherApps: true)
    }
    
    // MARK: - NSWindowDelegate
    
    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

private struct PinnedView: View {
    let image: NSImage
    let cgImage: CGImage?
    let contentSize: CGSize
    @State private var window: NSWindow?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let cgImage {
                    PinnedImageView(cgImage: cgImage, contentSize: contentSize)
                } else {
                    PinnedImageView(image: image, contentSize: contentSize)
                }
            }
            .frame(width: contentSize.width, height: contentSize.height)
            .fixedSize()
        }
        .frame(width: contentSize.width, height: contentSize.height)
        .background(Color.clear)
        .clipped()
        .background(WindowAccessor { window in
            if self.window == nil {
                self.window = window
                window.level = .floating
            }
        })
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            if let window = view?.window {
                onWindow(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class ImagePinnedWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            close()
            return
        }
        super.keyDown(with: event)
    }
}

private extension PinnedWindowController {
    static func alignFrameToBackingPixels(_ frame: CGRect, screen: NSScreen?) -> CGRect {
        guard let screen else { return frame }
        let scale = screen.backingScaleFactor
        let minX = floor(frame.minX * scale) / scale
        let minY = floor(frame.minY * scale) / scale
        let maxX = ceil(frame.maxX * scale) / scale
        let maxY = ceil(frame.maxY * scale) / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

private struct PinnedImageView: NSViewRepresentable {
    let image: NSImage?
    let cgImage: CGImage?
    let contentSize: CGSize

    init(image: NSImage, contentSize: CGSize) {
        self.image = image
        self.cgImage = nil
        self.contentSize = contentSize
    }

    init(cgImage: CGImage, contentSize: CGSize) {
        self.image = nil
        self.cgImage = cgImage
        self.contentSize = contentSize
    }

    func makeNSView(context: Context) -> NSImageView {
        if let cgImage {
            let view = PinnedCGImageView(frame: CGRect(origin: .zero, size: contentSize), cgImage: cgImage)
            return view
        }

        let view = PinnedNSImageView(frame: CGRect(origin: .zero, size: contentSize))
        view.image = image
        view.imageScaling = .scaleNone
        view.imageAlignment = .alignCenter
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.isOpaque = false
        return view
    }

    func updateNSView(_ nsView: NSImageView, context: Context) {
        if let cgImageView = nsView as? PinnedCGImageView, let cgImage {
            cgImageView.cgImage = cgImage
            cgImageView.needsDisplay = true
        } else {
            nsView.image = image
        }
        nsView.setFrameSize(contentSize)
    }
}

private final class PinnedCGImageView: NSImageView {
    var cgImage: CGImage

    init(frame frameRect: NSRect, cgImage: CGImage) {
        self.cgImage = cgImage
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var mouseDownCanMoveWindow: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        context.interpolationQuality = .none
        context.draw(cgImage, in: CGRect(origin: .zero, size: bounds.size))
    }
}

private final class PinnedNSImageView: NSImageView {
    override var mouseDownCanMoveWindow: Bool { true }
}
