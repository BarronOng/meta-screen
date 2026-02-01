import AppKit
import QuartzCore
import SwiftUI

struct SelectionDrawingItem {
    enum Kind {
        case stroke
        case rectangle
        case ellipse
        case text
    }

    var kind: Kind
    var points: [CGPoint] = []
    var rect: CGRect = .zero
    var color: NSColor
    var text: String = ""
    var fontSize: CGFloat = 16
    let id: UUID = UUID()  // 添加唯一标识符
}

// 可交互的文本视图（用于已保存的文本 - 只负责显示）
final class InteractiveTextView: NSView {
    var item: SelectionDrawingItem
    var onTap: ((InteractiveTextView) -> Void)?
    var onUpdate: ((SelectionDrawingItem) -> Void)?
    
    init(item: SelectionDrawingItem, onTap: @escaping (InteractiveTextView) -> Void, onUpdate: @escaping (SelectionDrawingItem) -> Void) {
        self.item = item
        self.onTap = onTap
        self.onUpdate = onUpdate
        super.init(frame: item.rect)
        wantsLayer = true
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: item.fontSize),
            .foregroundColor: item.color
        ]
        
        let textRect = CGRect(x: 4, y: 4, width: bounds.width - 8, height: bounds.height - 8)
        NSString(string: item.text).draw(in: textRect, withAttributes: attributes)
    }
    
    override func mouseDown(with event: NSEvent) {
        // 单击 = 通知父视图进入编辑状态
        onTap?(self)
    }
}

// 文本编辑器视图
final class TextEditorView: NSView, NSTextViewDelegate {
    private let textView: NSTextView
    private let scrollView: NSScrollView
    private var onCommit: ((String) -> Void)?
    private var onCancel: (() -> Void)?
    private var onEscape: (() -> Void)?
    private let borderLayer = CAShapeLayer()
    private var resizeHandles: [CAShapeLayer] = []
    private var dragStart: CGPoint?
    private var resizeHandle: Int?
    private var isDragging = false
    
    var textColor: NSColor = .black {
        didSet {
            textView.textColor = textColor
            textView.insertionPointColor = textColor
        }
    }
    
    var fontSize: CGFloat = 16 {
        didSet {
            textView.font = NSFont.systemFont(ofSize: fontSize)
            updateSize()
        }
    }
    
    init(initialText: String = "", color: NSColor, fontSize: CGFloat, onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void, onEscape: @escaping () -> Void) {
        self.onCommit = onCommit
        self.onCancel = onCancel
        self.onEscape = onEscape
        
        // 创建 ScrollView
        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        
        // 创建 TextView
        textView = NSTextView()
        textView.backgroundColor = .clear
        textView.textColor = color
        textView.insertionPointColor = color
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.isRichText = false
        textView.isFieldEditor = false
        textView.drawsBackground = false
        textView.string = initialText
        textView.textContainerInset = NSSize(width: 4, height: 4)
        
        // 禁用一些可能触发 XPC 警告的功能
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        
        // 配置 TextContainer
        if let textContainer = textView.textContainer {
            textContainer.widthTracksTextView = false
            textContainer.heightTracksTextView = false
            textContainer.containerSize = NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude)
        }
        
        scrollView.documentView = textView
        
        super.init(frame: .zero)
        
        self.textColor = color
        self.fontSize = fontSize
        
        wantsLayer = true
        addSubview(scrollView)
        
        // 设置蚂蚁线边框和手柄
        setupBorder()
        
        textView.delegate = self
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func setupBorder() {
        guard let layer = self.layer else { return }
        
        borderLayer.strokeColor = NSColor.black.cgColor
        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.lineWidth = 1
        borderLayer.lineDashPattern = [4, 4]
        layer.addSublayer(borderLayer)
        
        // 创建蚂蚁线动画
        let animation = CABasicAnimation(keyPath: "lineDashPhase")
        animation.fromValue = 0
        animation.toValue = 8
        animation.duration = 0.5
        animation.repeatCount = .infinity
        borderLayer.add(animation, forKey: "dashAnimation")
        
        // 创建 8 个调整手柄
        for _ in 0..<8 {
            let handle = CAShapeLayer()
            handle.fillColor = NSColor.white.cgColor
            handle.strokeColor = NSColor.black.cgColor
            handle.lineWidth = 1
            layer.addSublayer(handle)
            resizeHandles.append(handle)
        }
    }
    
    override func layout() {
        super.layout()
        scrollView.frame = bounds.insetBy(dx: 2, dy: 2)
        borderLayer.path = CGPath(rect: bounds, transform: nil)
        updateHandles()
        updateSize()
    }
    
    private func updateHandles() {
        let handleSize: CGFloat = 6
        let positions: [CGPoint] = [
            CGPoint(x: 0, y: bounds.height),              // 左上
            CGPoint(x: bounds.width / 2, y: bounds.height), // 中上
            CGPoint(x: bounds.width, y: bounds.height),   // 右上
            CGPoint(x: 0, y: bounds.height / 2),          // 左中
            CGPoint(x: bounds.width, y: bounds.height / 2), // 右中
            CGPoint(x: 0, y: 0),                          // 左下
            CGPoint(x: bounds.width / 2, y: 0),           // 中下
            CGPoint(x: bounds.width, y: 0)                // 右下
        ]
        
        for (index, position) in positions.enumerated() {
            let handleRect = CGRect(
                x: position.x - handleSize / 2,
                y: position.y - handleSize / 2,
                width: handleSize,
                height: handleSize
            )
            resizeHandles[index].path = CGPath(ellipseIn: handleRect, transform: nil)
        }
    }
    
    func updateSize() {
        guard !isDragging && resizeHandle == nil else { return }  // 拖动或调整大小时不自动更新
        
        guard let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }
        
        layoutManager.ensureLayout(for: textContainer)
        let usedRect = layoutManager.usedRect(for: textContainer)
        
        let width = max(60, usedRect.width + 16)
        let height = max(30, usedRect.height + 16)
        
        frame.size = CGSize(width: width, height: height)
        scrollView.frame = bounds.insetBy(dx: 2, dy: 2)
        borderLayer.path = CGPath(rect: bounds, transform: nil)
        updateHandles()
        
        textView.frame = CGRect(x: 0, y: 0, width: width - 4, height: height - 4)
    }
    
    func activate() {
        window?.makeFirstResponder(textView)
        // 将光标移动到文字末尾，而不是全选
        let textLength = textView.string.count
        textView.setSelectedRange(NSRange(location: textLength, length: 0))
    }
    
    func textDidChange(_ notification: Notification) {
        updateSize()
    }
    
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        dragStart = point
        
        // 检查是否点击了调整手柄
        let handleSize: CGFloat = 6
        let positions: [CGPoint] = [
            CGPoint(x: 0, y: bounds.height),
            CGPoint(x: bounds.width / 2, y: bounds.height),
            CGPoint(x: bounds.width, y: bounds.height),
            CGPoint(x: 0, y: bounds.height / 2),
            CGPoint(x: bounds.width, y: bounds.height / 2),
            CGPoint(x: 0, y: 0),
            CGPoint(x: bounds.width / 2, y: 0),
            CGPoint(x: bounds.width, y: 0)
        ]
        
        for (index, handlePos) in positions.enumerated() {
            let handleRect = CGRect(
                x: handlePos.x - handleSize / 2,
                y: handlePos.y - handleSize / 2,
                width: handleSize * 2,  // 扩大点击区域
                height: handleSize * 2
            )
            if handleRect.contains(point) {
                resizeHandle = index
                return
            }
        }
        
        // 检查是否点击在边框区域（用于移动）
        let borderInset: CGFloat = 8
        let innerRect = bounds.insetBy(dx: borderInset, dy: borderInset)
        if !innerRect.contains(point) {
            isDragging = true
            return
        }
        
        // 否则让 textView 处理（用于文本编辑）
        super.mouseDown(with: event)
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let point = convert(event.locationInWindow, from: nil)
        let delta = CGPoint(x: point.x - start.x, y: point.y - start.y)
        
        if let handle = resizeHandle {
            // 调整大小
            var newFrame = frame
            var newOrigin = frame.origin
            
            switch handle {
            case 0: // 左上
                newOrigin.x += delta.x
                newFrame.size.width -= delta.x
                newFrame.size.height += delta.y
            case 1: // 中上
                newFrame.size.height += delta.y
            case 2: // 右上
                newFrame.size.width += delta.x
                newFrame.size.height += delta.y
            case 3: // 左中
                newOrigin.x += delta.x
                newFrame.size.width -= delta.x
            case 4: // 右中
                newFrame.size.width += delta.x
            case 5: // 左下
                newOrigin.x += delta.x
                newOrigin.y += delta.y
                newFrame.size.width -= delta.x
                newFrame.size.height -= delta.y
            case 6: // 中下
                newOrigin.y += delta.y
                newFrame.size.height -= delta.y
            case 7: // 右下
                newOrigin.y += delta.y
                newFrame.size.width += delta.x
                newFrame.size.height -= delta.y
            default:
                break
            }
            
            // 确保最小尺寸
            if newFrame.size.width >= 60 && newFrame.size.height >= 30 {
                frame.origin = newOrigin
                frame.size = newFrame.size
                scrollView.frame = bounds.insetBy(dx: 2, dy: 2)
                borderLayer.path = CGPath(rect: bounds, transform: nil)
                updateHandles()
                textView.frame = CGRect(x: 0, y: 0, width: newFrame.size.width - 4, height: newFrame.size.height - 4)
            }
        } else if isDragging {
            // 移动整个编辑器
            var newFrame = frame
            newFrame.origin.x += delta.x
            newFrame.origin.y += delta.y
            frame = newFrame
        } else {
            // 让 textView 处理文本选择
            super.mouseDragged(with: event)
        }
        
        dragStart = point
    }
    
    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        resizeHandle = nil
        isDragging = false
        super.mouseUp(with: event)
    }
    
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            // 取消编辑并传递 Escape 给父视图
            onCancel?()
            // 通知父视图处理 Escape（用于退出截图）
            DispatchQueue.main.async { [weak self] in
                self?.onEscape?()
            }
        } else if event.keyCode == 36 && event.modifierFlags.contains(.command) { // Cmd+Enter
            commit()
        } else {
            super.keyDown(with: event)
        }
    }
    
    private func commit() {
        let text = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        onCommit?(text)
    }
    
    func getText() -> String {
        return textView.string
    }
}

// 选择状态
enum SelectionState {
    case selecting    // 正在拖拽选择
    case selected     // 已选择，显示调整手柄和工具栏
    case pinned       // Pin后的浮动状态
}

// 调整手柄位置
enum HandlePosition: CaseIterable {
    case topLeft, top, topRight
    case left, right
    case bottomLeft, bottom, bottomRight
    
    var cursor: NSCursor {
        switch self {
        case .topLeft, .bottomRight: return .arrow // 对角线调整
        case .topRight, .bottomLeft: return .arrow // 对角线调整
        case .top, .bottom: return .resizeUpDown
        case .left, .right: return .resizeLeftRight
        }
    }
}

final class SelectionView: NSView {
    private let screenFrame: CGRect
    private var onSelection: (CGRect) -> Void
    private var onCancel: () -> Void
    
    // 回调
    var onCopy: ((CGRect, [SelectionDrawingItem]) -> Void)?
    var onSave: ((CGRect, [SelectionDrawingItem]) -> Void)?
    var onPin: ((CGRect, [SelectionDrawingItem]) -> Void)?

    // 状态管理
    private var state: SelectionState = .selecting
    private var startPoint: CGPoint?
    private var currentPoint: CGPoint?
    private var selectionRect: CGRect?
    
    // 调整手柄相关
    private var activeHandle: HandlePosition?
    private var handleSize: CGFloat = 8.0

    // 绘制工具
    private var drawingItems: [SelectionDrawingItem] = []
    private var redoItems: [SelectionDrawingItem] = []
    private var currentTool: DrawingTool?
    private var currentColor: NSColor = .systemRed
    private var textValue: String = "Text"
    private var textSize: CGFloat = 16
    private var drawingPoints: [CGPoint] = []
    private var drawingStart: CGPoint?
    private var drawingCurrent: CGPoint?
    private var isDrawing = false
    
    // 文本编辑
    private var activeTextEditor: TextEditorView?
    private var interactiveTextViews: [UUID: InteractiveTextView] = [:]  // 存储可交互的文本视图
    
    // 图层
    private let maskLayer = CAShapeLayer()
    private let selectionLayer = CAShapeLayer()
    private var handleLayers: [HandlePosition: CAShapeLayer] = [:]
    private let drawingLayer = CALayer()
    private var paletteView: NSStackView?
    private var textControlsView: NSStackView?
    private var textSizeLabel: NSTextField?
    
    // 工具栏
    private var toolbarView: SelectionToolbarView?
    
    // 性能优化
    private var lastUpdateTime: TimeInterval = 0
    private let updateThreshold: TimeInterval = 1.0 / 60.0 // 60 FPS

    init(screenFrame: CGRect, onSelection: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void) {
        self.screenFrame = screenFrame
        self.onSelection = onSelection
        self.onCancel = onCancel
        super.init(frame: CGRect(origin: .zero, size: screenFrame.size))
        wantsLayer = true
        setupLayers()
    }

    required init?(coder: NSCoder) {
        nil
    }
    
    private func setupLayers() {
        guard let layer = self.layer else { return }
        
        // 设置遮罩层
        maskLayer.fillRule = .evenOdd
        maskLayer.fillColor = NSColor.black.withAlphaComponent(0.4).cgColor
        layer.addSublayer(maskLayer)
        
        // 设置选择框层
        selectionLayer.strokeColor = NSColor.systemBlue.cgColor
        selectionLayer.lineWidth = 2
        selectionLayer.fillColor = NSColor.clear.cgColor
        layer.addSublayer(selectionLayer)

        // 绘制层
        drawingLayer.masksToBounds = true
        drawingLayer.contentsGravity = .resize
        drawingLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 1.0
        layer.addSublayer(drawingLayer)
        
        // 创建调整手柄层
        for position in HandlePosition.allCases {
            let handleLayer = CAShapeLayer()
            handleLayer.fillColor = NSColor.systemBlue.cgColor
            handleLayer.strokeColor = NSColor.white.cgColor
            handleLayer.lineWidth = 2
            handleLayer.isHidden = true
            layer.addSublayer(handleLayer)
            handleLayers[position] = handleLayer
        }
    }

    // MARK: - Responder
    
    override var acceptsFirstResponder: Bool {
        true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            DispatchQueue.main.async { [onCancel] in
                onCancel()
            }
        }
    }
    
    // MARK: - Mouse Events

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        
        switch state {
        case .selecting:
            // 开始新的选择
            startPoint = point
            currentPoint = point
            updateLayers()
            
        case .selected:
            // 如果有活动的文本编辑器
            if let editor = activeTextEditor {
                // 检查是否点击在编辑器内部
                if editor.frame.contains(point) {
                    // 让编辑器处理（继续编辑）
                    return
                } else {
                    // 点击在编辑器外部，提交当前编辑
                    let text = editor.getText()
                    commitTextEditor(text: text)
                    // 继续处理下面的逻辑（可能是选择其他文本或开始绘制）
                }
            }
            
            // 检查是否点击了可交互的文本视图（单击 = 直接进入编辑状态）
            var clickedTextView = false
            for (id, textView) in interactiveTextViews {
                if textView.frame.contains(point) {
                    // 单击文字 → 直接进入编辑模式
                    editTextView(textView, id: id)
                    clickedTextView = true
                    return
                }
            }
            
            // 检查是否点击了调整手柄
            if let handle = handleAt(point: point) {
                activeHandle = handle
                handle.cursor.set()
            } else if let rect = selectionRect, rect.contains(point) {
                // 在选择区域内部开始绘制
                startDrawing(at: point)
            } else {
                // 点击了遮罩区域，取消选择
                cancelSelection()
            }
            
        case .pinned:
            // Pin 状态下可以拖动整个区域
            startPoint = point
        }
    }
    
    private func editTextView(_ textView: InteractiveTextView, id: UUID) {
        // 如果有活动的编辑器，先提交它
        if let existingEditor = activeTextEditor {
            let text = existingEditor.getText()
            commitTextEditor(text: text)
        }
        
        // 移除交互式文本视图
        textView.removeFromSuperview()
        interactiveTextViews.removeValue(forKey: id)
        
        // 从 drawingItems 中移除
        if let index = drawingItems.firstIndex(where: { $0.id == id }) {
            let item = drawingItems.remove(at: index)
            
            // 创建编辑器
            let editor = TextEditorView(
                initialText: item.text,
                color: item.color,
                fontSize: item.fontSize,
                onCommit: { [weak self] text in
                    self?.commitTextEditor(text: text)
                },
                onCancel: { [weak self] in
                    self?.cancelTextEditor()
                },
                onEscape: { [weak self] in
                    self?.onCancel()
                }
            )
            
            // 设置位置（使用文本视图的frame）
            editor.frame = textView.frame
            addSubview(editor)
            activeTextEditor = editor
            
            // 激活编辑器，显示光标并全选文本
            DispatchQueue.main.async {
                editor.activate()
            }
            
            // 更新绘制层
            updateDrawingLayer()
            
            #if DEBUG
            print("[EditText] Switched to edit mode for text: '\(item.text)'")
            #endif
        }
    }

    override func mouseDragged(with event: NSEvent) {
        // 性能优化：限制刷新率
        let currentTime = CACurrentMediaTime()
        guard currentTime - lastUpdateTime >= updateThreshold else {
            return
        }
        lastUpdateTime = currentTime

        let point = convert(event.locationInWindow, from: nil)
        
        switch state {
        case .selecting:
            // 更新选择区域
            currentPoint = point
            updateLayers()
            
        case .selected:
            // 拖动调整手柄
            if let handle = activeHandle {
                adjustSelection(handle: handle, to: point)
            } else if isDrawing {
                updateDrawing(at: point)
            }
            
        case .pinned:
            // 拖动整个选择区域
            if let start = startPoint, var rect = selectionRect {
                let delta = CGPoint(x: point.x - start.x, y: point.y - start.y)
                rect.origin.x += delta.x
                rect.origin.y += delta.y
                selectionRect = rect
                startPoint = point
                updateLayers()
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = startPoint, let end = currentPoint else {
            if state == .selecting {
                DispatchQueue.main.async { [onCancel] in
                    onCancel()
                }
            }
            return
        }
        
        switch state {
        case .selecting:
            // 完成选择，进入 selected 状态
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            
            guard rect.width > 10 && rect.height > 10 else {
                // 选择区域太小，取消
                DispatchQueue.main.async { [onCancel] in
                    onCancel()
                }
                return
            }
            
            selectionRect = rect
            state = .selected
            updateLayers()
            showHandles()
            
            #if DEBUG
            print("[SelectionView] Selection completed: \(rect)")
            #endif
            
        case .selected:
            // 完成调整
            activeHandle = nil
            NSCursor.arrow.set()
            if isDrawing {
                finishDrawing()
            }
            
        case .pinned:
            // 完成拖动
            startPoint = nil
        }
    }
    
    override func mouseMoved(with event: NSEvent) {
        guard state == .selected else { return }
        
        let point = convert(event.locationInWindow, from: nil)
        
        // 根据鼠标位置更新光标
        if let handle = handleAt(point: point) {
            handle.cursor.set()
        } else if let rect = selectionRect, rect.contains(point) {
            // 根据当前工具设置光标
            if currentTool == .text {
                NSCursor.iBeam.set()
            } else {
                NSCursor.arrow.set()
            }
        } else {
            NSCursor.arrow.set()
        }
    }
    
    // MARK: - Helper Methods
    
    private func updateLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        
        // 更新遮罩层
        updateMaskLayer()
        
        // 更新选择框层
        updateSelectionLayer()
        
        // 更新调整手柄
        if state == .selected {
            updateHandlePositions()
            updateToolbarPosition()
            updateDrawingLayer()
        }
        
        CATransaction.commit()
    }
    
    private func updateMaskLayer() {
        let path = CGMutablePath()
        
        // Pin 状态下不显示遮罩
        if state == .pinned {
            maskLayer.path = nil
            return
        }
        
        // 外部矩形（整个屏幕）
        path.addRect(bounds)
        
        // 减去选择区域（镂空）
        if state != .selecting, let rect = selectionRect {
            path.addRect(rect)
        } else if state == .selecting, let start = startPoint, let end = currentPoint {
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            path.addRect(rect)
        }
        
        maskLayer.path = path
    }
    
    private func updateSelectionLayer() {
        let rect: CGRect?
        
        if state != .selecting, let selection = selectionRect {
            rect = selection
        } else if state == .selecting, let start = startPoint, let end = currentPoint {
            rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
        } else {
            rect = nil
        }
        
        if let rect = rect {
            let path = CGPath(rect: rect, transform: nil)
            selectionLayer.path = path
            
            // Pin 状态下使用阴影效果，去掉蓝色边框
            if state == .pinned {
                selectionLayer.strokeColor = NSColor.clear.cgColor
                selectionLayer.fillColor = NSColor.clear.cgColor
                selectionLayer.shadowColor = NSColor.black.cgColor
                selectionLayer.shadowOpacity = 0.6
                selectionLayer.shadowRadius = 15
                selectionLayer.shadowOffset = CGSize(width: 0, height: -3)
                
                // 给选择区域添加一个微弱的填充，这样阴影才会显示
                let shadowPath = CGPath(rect: rect, transform: nil)
                selectionLayer.path = shadowPath
                selectionLayer.fillColor = NSColor.white.withAlphaComponent(0.01).cgColor
            } else {
                // 正常状态：蓝色边框，无阴影
                selectionLayer.strokeColor = NSColor.systemBlue.cgColor
                selectionLayer.fillColor = NSColor.clear.cgColor
                selectionLayer.shadowOpacity = 0
            }
        } else {
            selectionLayer.path = nil
        }
    }
    
    private func showHandles() {
        for (_, layer) in handleLayers {
            layer.isHidden = false
        }
        updateHandlePositions()
        showToolbar()
        updateDrawingLayer()
    }
    
    private func hideHandles() {
        for (_, layer) in handleLayers {
            layer.isHidden = true
        }
        hideToolbar()
        drawingLayer.contents = nil
    }
    
    private func showToolbar() {
        guard let rect = selectionRect else { return }
        
        // 创建工具栏（如果还没创建）
        if toolbarView == nil {
            let toolbar = SelectionToolbarView()
            toolbar.onCopy = { [weak self] in
                self?.handleCopy()
            }
            toolbar.onSave = { [weak self] in
                self?.handleSave()
            }
            toolbar.onPin = { [weak self] in
                self?.handlePin()
            }
            toolbar.onCancel = { [weak self] in
                self?.onCancel()
            }
            toolbar.onUndo = { [weak self] in
                self?.undoDrawing()
            }
            toolbar.onRedo = { [weak self] in
                self?.redoDrawing()
            }
            toolbar.onClear = { [weak self] in
                self?.clearDrawings()
            }
            toolbar.onTool = { [weak self] tool in
                guard let self else { return }
                self.currentTool = (self.currentTool == tool) ? nil : tool
                self.toolbarView?.currentTool = self.currentTool
                self.updatePaletteVisibility()
                self.updateToolbarPosition()
            }
            toolbar.onColor = { [weak self] color in
                self?.currentColor = color
                self?.updatePaletteSelection()
            }
            toolbar.onTextChange = { [weak self] text in
                self?.textValue = text
            }
            addSubview(toolbar)
            toolbarView = toolbar
        }

        if paletteView == nil {
            let palette = makePaletteView()
            addSubview(palette)
            paletteView = palette
        }
        
        // 定位工具栏在选择框底部外侧
        if let toolbar = toolbarView {
            toolbar.currentTool = currentTool
            toolbar.layoutSubtreeIfNeeded()
            let toolbarSize = toolbar.fittingSize
            let toolbarHeight: CGFloat = max(44, toolbarSize.height)
            let toolbarWidth: CGFloat = max(360, toolbarSize.width)
            
            // 计算工具栏位置（底部居中，位于选择框外部）
            let toolbarX = rect.midX - toolbarWidth / 2
            let toolbarY = rect.minY - toolbarHeight - 8
            
            toolbar.frame = CGRect(
                x: toolbarX,
                y: toolbarY,
                width: toolbarWidth,
                height: toolbarHeight
            )
            toolbar.isHidden = false
        }

        updatePaletteVisibility()
        updatePalettePosition()
    }
    
    private func hideToolbar() {
        toolbarView?.isHidden = true
        paletteView?.isHidden = true
    }
    
    private func updateToolbarPosition() {
        guard let rect = selectionRect, let toolbar = toolbarView else { return }
        toolbar.currentTool = currentTool
        toolbar.layoutSubtreeIfNeeded()
        let toolbarSize = toolbar.fittingSize
        let toolbarHeight: CGFloat = max(44, toolbarSize.height)
        let toolbarWidth: CGFloat = max(360, toolbarSize.width)
        
        let toolbarX = rect.midX - toolbarWidth / 2
        let toolbarY = rect.minY - toolbarHeight - 8
        
        toolbar.frame = CGRect(
            x: toolbarX,
            y: toolbarY,
            width: toolbarWidth,
            height: toolbarHeight
        )

        updatePalettePosition()
    }
    
    // MARK: - Toolbar Actions
    
    private func handleCopy() {
        print("[SelectionView] handleCopy called")
        guard let rect = getSelectionRect() else {
            print("[SelectionView] No selection rect")
            return
        }
        print("[SelectionView] Selection rect: \(rect)")
        finalizeCurrentDrawingIfNeeded()
        print("[SelectionView] Calling onCopy callback with \(drawingItems.count) items")
        onCopy?(rect, drawingItems)
        // 复制后关闭
        DispatchQueue.main.async { [weak self] in
            self?.onCancel()
        }
    }
    
    private func handleSave() {
        print("[SelectionView] handleSave called")
        guard let rect = getSelectionRect() else {
            print("[SelectionView] No selection rect")
            return
        }
        print("[SelectionView] Selection rect: \(rect)")
        finalizeCurrentDrawingIfNeeded()
        print("[SelectionView] Calling onSave callback with \(drawingItems.count) items")
        onSave?(rect, drawingItems)
        // 保存后关闭
        DispatchQueue.main.async { [weak self] in
            self?.onCancel()
        }
    }
    
    private func handlePin() {
        guard let rect = getSelectionRect() else { return }
        finalizeCurrentDrawingIfNeeded()
        pin()
        onPin?(rect, drawingItems)
    }
    
    // 辅助方法：用于最终输出时绘制文本（在 CaptureController 中使用）
    static func drawTextItem(_ item: SelectionDrawingItem, in context: CGContext? = nil) {
        guard item.kind == .text else { return }
        
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: item.fontSize),
            .foregroundColor: item.color
        ]
        
        NSString(string: item.text).draw(at: item.rect.origin, withAttributes: attributes)
    }

    private func startDrawing(at point: CGPoint) {
        guard let currentTool else { return }
        guard let rect = selectionRect else { return }
        
        // 如果是文本工具，创建文本编辑器
        if currentTool == .text {
            createTextEditor(at: point)
            return
        }
        
        isDrawing = true
        let local = CGPoint(x: point.x - rect.origin.x, y: point.y - rect.origin.y)
        switch currentTool {
        case .pen:
            drawingPoints = [local]
        case .rectangle, .ellipse:
            drawingStart = local
            drawingCurrent = local
        case .text:
            break // 已经在上面处理
        }
        updateDrawingLayer()
    }
    
    private func createTextEditor(at point: CGPoint) {
        guard let rect = selectionRect else { return }
        
        // 如果有活动的编辑器，先提交它
        if let existingEditor = activeTextEditor {
            let text = existingEditor.getText()
            commitTextEditor(text: text)
        }
        
        let editor = TextEditorView(
            initialText: "",
            color: currentColor,
            fontSize: textSize,
            onCommit: { [weak self] text in
                self?.commitTextEditor(text: text)
            },
            onCancel: { [weak self] in
                self?.cancelTextEditor()
            },
            onEscape: { [weak self] in
                // 处理 Escape：退出整个截图
                self?.onCancel()
            }
        )
        
        // 设置初始位置和大小
        editor.frame = CGRect(origin: point, size: CGSize(width: 120, height: 40))
        addSubview(editor)
        activeTextEditor = editor
        
        // 激活编辑器，显示光标
        DispatchQueue.main.async {
            editor.activate()
        }
        
        #if DEBUG
        print("[CreateText] New text editor created at: \(point)")
        #endif
    }
    
    private func commitTextEditor(text: String) {
        guard let editor = activeTextEditor,
              let rect = selectionRect else { 
            #if DEBUG
            print("[TextEditor] Cannot commit: editor or rect is nil")
            #endif
            return 
        }
        
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        
        #if DEBUG
        print("[TextEditor] Committing text: '\(trimmedText)'")
        #endif
        
        guard !trimmedText.isEmpty else {
            #if DEBUG
            print("[TextEditor] Text is empty, canceling")
            #endif
            cancelTextEditor()
            return
        }
        
        // 计算相对于选择区域的位置
        let globalFrame = editor.frame
        let localOrigin = CGPoint(
            x: globalFrame.origin.x - rect.origin.x,
            y: globalFrame.origin.y - rect.origin.y
        )
        
        #if DEBUG
        print("[TextEditor] Global frame: \(globalFrame)")
        print("[TextEditor] Local origin: \(localOrigin)")
        print("[TextEditor] Selection rect: \(rect)")
        #endif
        
        // 创建文本项
        let item = SelectionDrawingItem(
            kind: .text,
            rect: CGRect(origin: localOrigin, size: globalFrame.size),
            color: currentColor,
            text: trimmedText,
            fontSize: textSize
        )
        
        drawingItems.append(item)
        redoItems.removeAll()
        
        // 创建可交互的文本视图
        createInteractiveTextView(for: item, at: globalFrame.origin)
        
        #if DEBUG
        print("[TextEditor] Added text item. Total items: \(drawingItems.count)")
        #endif
        
        // 移除编辑器并更新
        editor.removeFromSuperview()
        activeTextEditor = nil
        updateDrawingLayer()
        
        #if DEBUG
        print("[TextEditor] Drawing layer updated")
        #endif
    }
    
    private func createInteractiveTextView(for item: SelectionDrawingItem, at globalOrigin: CGPoint) {
        guard item.kind == .text else { return }
        guard let rect = selectionRect else { return }
        
        // 创建可变的 item，使用全局坐标
        var mutableItem = item
        // globalOrigin 已经是全局坐标（相对于 SelectionView）
        // 但是 item.rect.size 是正确的
        mutableItem.rect = CGRect(origin: globalOrigin, size: item.rect.size)
        
        let textView = InteractiveTextView(
            item: mutableItem,
            onTap: { [weak self] tappedView in
                // 单击 = 直接进入编辑状态
                self?.handleTextViewTap(tappedView)
            },
            onUpdate: { [weak self] updatedItem in
                self?.updateTextItem(updatedItem)
            }
        )
        
        addSubview(textView)
        interactiveTextViews[item.id] = textView
        
        #if DEBUG
        print("[InteractiveText] Created at global: \(globalOrigin), size: \(item.rect.size)")
        #endif
    }
    
    private func handleTextViewTap(_ textView: InteractiveTextView) {
        // 查找对应的ID
        if let id = interactiveTextViews.first(where: { $0.value === textView })?.key {
            editTextView(textView, id: id)
        }
    }
    
    private func updateTextItem(_ updatedItem: SelectionDrawingItem) {
        // 更新 drawingItems 中的对应项
        if let index = drawingItems.firstIndex(where: { $0.id == updatedItem.id }) {
            guard let rect = selectionRect else { return }
            
            // 转换为相对坐标
            var localItem = updatedItem
            localItem.rect.origin.x -= rect.origin.x
            localItem.rect.origin.y -= rect.origin.y
            
            drawingItems[index] = localItem
            updateDrawingLayer()
        }
    }
    
    private func cancelTextEditor() {
        activeTextEditor?.removeFromSuperview()
        activeTextEditor = nil
        
        // 恢复正常的键盘事件处理
        window?.makeFirstResponder(self)
    }

    private func updateDrawing(at point: CGPoint) {
        guard let currentTool else { return }
        guard let rect = selectionRect else { return }
        let local = CGPoint(x: point.x - rect.origin.x, y: point.y - rect.origin.y)
        switch currentTool {
        case .pen:
            drawingPoints.append(local)
        case .rectangle, .ellipse:
            drawingCurrent = local
        case .text:
            drawingCurrent = local
        }
        updateDrawingLayer()
    }

    private func finishDrawing() {
        guard let currentTool else { return }
        
        // 文本工具由编辑器单独处理
        if currentTool == .text {
            return
        }
        
        defer {
            drawingPoints.removeAll()
            drawingStart = nil
            drawingCurrent = nil
            isDrawing = false
            updateDrawingLayer()
        }

        switch currentTool {
        case .pen:
            if drawingPoints.count > 1 {
                let item = SelectionDrawingItem(kind: .stroke, points: drawingPoints, color: currentColor)
                drawingItems.append(item)
                redoItems.removeAll()
            }
        case .rectangle:
            if let rect = currentDrawingRect() {
                let item = SelectionDrawingItem(kind: .rectangle, rect: rect, color: currentColor)
                drawingItems.append(item)
                redoItems.removeAll()
            }
        case .ellipse:
            if let rect = currentDrawingRect() {
                let item = SelectionDrawingItem(kind: .ellipse, rect: rect, color: currentColor)
                drawingItems.append(item)
                redoItems.removeAll()
            }
        case .text:
            break // 文本由编辑器处理
        }
    }

    private func finalizeCurrentDrawingIfNeeded() {
        // 提交活动的文本编辑器
        if let editor = activeTextEditor {
            let text = editor.getText()
            commitTextEditor(text: text)
        }
        
        if isDrawing {
            finishDrawing()
        }
    }

    private func currentDrawingRect() -> CGRect? {
        guard let start = drawingStart, let current = drawingCurrent else { return nil }
        return CGRect(
            x: min(start.x, current.x),
            y: min(start.y, current.y),
            width: abs(current.x - start.x),
            height: abs(current.y - start.y)
        )
    }

    private func updateDrawingLayer() {
        guard let rect = selectionRect else {
            drawingLayer.contents = nil
            return
        }

        let imageSize = rect.size
        guard imageSize.width > 0, imageSize.height > 0 else {
            drawingLayer.contents = nil
            return
        }

        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1.0
        let pixelSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        guard let bitmapRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(pixelSize.width),
            pixelsHigh: Int(pixelSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return
        }

        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmapRep)
        NSGraphicsContext.current = context
        NSGraphicsContext.current?.cgContext.setFillColor(NSColor.clear.cgColor)
        NSGraphicsContext.current?.cgContext.fill(CGRect(origin: .zero, size: pixelSize))
        NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)

        let itemsToDraw = drawingItems + currentDraftItems()
        for item in itemsToDraw {
            draw(item: item)
        }

        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: imageSize)
        image.addRepresentation(bitmapRep)

        drawingLayer.frame = rect
        drawingLayer.contents = image
        drawingLayer.contentsScale = scale
    }

    private func makePaletteView() -> NSStackView {
        let palette = NSStackView()
        palette.orientation = .horizontal
        palette.spacing = 6
        palette.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        palette.wantsLayer = true
        palette.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.95).cgColor
        palette.layer?.cornerRadius = 10
        palette.layer?.shadowColor = NSColor.black.cgColor
        palette.layer?.shadowOpacity = 0.2
        palette.layer?.shadowRadius = 6
        palette.layer?.shadowOffset = CGSize(width: 0, height: -2)
        palette.layer?.zPosition = 3

        let colors: [NSColor] = [
            .systemRed, .systemOrange, .systemYellow, .systemGreen,
            .systemBlue, .systemPurple, .black, .white
        ]
        for (index, color) in colors.enumerated() {
            let button = NSButton()
            button.bezelStyle = .shadowlessSquare
            button.setButtonType(.momentaryPushIn)
            button.title = ""
            button.target = self
            button.action = #selector(paletteColorTapped(_:))
            button.isBordered = false  // 禁用边框，避免系统着色
            button.wantsLayer = true
            button.layer?.cornerRadius = 11
            button.layer?.masksToBounds = true
            button.layer?.backgroundColor = color.cgColor
            button.layer?.borderWidth = 1
            button.layer?.borderColor = NSColor.white.withAlphaComponent(0.4).cgColor
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 22).isActive = true
            button.heightAnchor.constraint(equalToConstant: 22).isActive = true
            button.tag = index
            palette.addArrangedSubview(button)
        }

        let customButton = NSButton()
        customButton.bezelStyle = .shadowlessSquare
        customButton.setButtonType(.momentaryPushIn)
        customButton.title = ""
        customButton.target = self
        customButton.action = #selector(customColorTapped(_:))
        customButton.isBordered = false  // 禁用边框，避免系统着色
        customButton.wantsLayer = true
        customButton.layer?.cornerRadius = 11
        customButton.layer?.masksToBounds = true
        customButton.layer?.borderWidth = 1
        customButton.layer?.borderColor = NSColor.white.withAlphaComponent(0.4).cgColor
        customButton.translatesAutoresizingMaskIntoConstraints = false
        customButton.widthAnchor.constraint(equalToConstant: 22).isActive = true
        customButton.heightAnchor.constraint(equalToConstant: 22).isActive = true
        customButton.layer?.backgroundColor = gradientColorImage(size: CGSize(width: 22, height: 22)).cgColor
        customButton.tag = colors.count
        palette.addArrangedSubview(customButton)

        let textControls = makeTextControlsView()
        palette.addArrangedSubview(textControls)
        textControlsView = textControls
        return palette
    }

    private func updatePaletteVisibility() {
        guard let paletteView else { return }
        let show = state == .selected && currentTool != nil
        paletteView.isHidden = !show
        // 对于文本工具，隐藏输入框控件（因为我们现在在画布上直接输入）
        textControlsView?.isHidden = true
        updateTextSizeLabel()
        updatePaletteSelection()
    }

    private func updatePaletteSelection() {
        guard let paletteView else { return }
        for case let button as NSButton in paletteView.arrangedSubviews {
            guard let layer = button.layer else { continue }
            let isSelected = layer.backgroundColor == currentColor.cgColor
            layer.borderWidth = isSelected ? 2 : 1
            layer.borderColor = isSelected ? NSColor.controlAccentColor.cgColor : NSColor.white.withAlphaComponent(0.4).cgColor
        }
    }

    private func makeTextControlsView() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 4)

        let label = NSTextField(labelWithString: "A")
        label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor

        let textField = NSTextField(string: textValue)
        textField.placeholderString = "Text"
        textField.font = NSFont.systemFont(ofSize: 12)
        textField.target = self
        textField.action = #selector(textChanged(_:))
        textField.bezelStyle = .roundedBezel
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let valueLabel = NSTextField(labelWithString: "\(Int(textSize))")
        valueLabel.font = NSFont.systemFont(ofSize: 11)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.widthAnchor.constraint(equalToConstant: 24).isActive = true
        textSizeLabel = valueLabel

        let stepper = NSStepper()
        stepper.minValue = 10
        stepper.maxValue = 64
        stepper.increment = 1
        stepper.integerValue = Int(textSize)
        stepper.target = self
        stepper.action = #selector(textSizeChanged(_:))

        stack.addArrangedSubview(label)
        stack.addArrangedSubview(textField)
        stack.addArrangedSubview(valueLabel)
        stack.addArrangedSubview(stepper)
        stack.isHidden = true
        return stack
    }

    private func updateTextSizeLabel() {
        textSizeLabel?.stringValue = "\(Int(textSize))"
    }

    private func updatePalettePosition() {
        guard let rect = selectionRect, let paletteView else { return }
        paletteView.layoutSubtreeIfNeeded()
        let size = paletteView.fittingSize
        let width = max(180, size.width)
        let height = max(36, size.height)
        let x = rect.midX - width / 2
        let y = rect.minY - (toolbarView?.frame.height ?? 0) - height - 14
        paletteView.frame = CGRect(x: x, y: y, width: width, height: height)
    }

    @objc private func paletteColorTapped(_ sender: NSButton) {
        guard let paletteView else { return }
        let colors: [NSColor] = [
            .systemRed, .systemOrange, .systemYellow, .systemGreen,
            .systemBlue, .systemPurple, .black, .white
        ]
        let index = min(max(sender.tag, 0), colors.count - 1)
        currentColor = colors[index]
        
        // 更新活动的文本编辑器颜色
        if let editor = activeTextEditor {
            editor.textColor = currentColor
        }
        
        updatePaletteSelection()
    }

    @objc private func customColorTapped(_ sender: NSButton) {
        let panel = NSColorPanel.shared
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorPanelChanged(_ sender: NSColorPanel) {
        currentColor = sender.color
        
        // 更新活动的文本编辑器颜色
        if let editor = activeTextEditor {
            editor.textColor = currentColor
        }
        
        updatePaletteSelection()
    }

    @objc private func textSizeChanged(_ sender: NSStepper) {
        textSize = CGFloat(sender.integerValue)
        updateTextSizeLabel()
        
        // 更新活动的文本编辑器
        if let editor = activeTextEditor {
            editor.fontSize = textSize
        }
    }

    @objc private func textChanged(_ sender: NSTextField) {
        textValue = sender.stringValue
    }

    private func gradientColorImage(size: CGSize) -> NSColor {
        let image = NSImage(size: size)
        image.lockFocus()
        let gradient = NSGradient(colors: [
            .red, .orange, .yellow, .green, .cyan, .blue, .purple, .red
        ]) ?? NSGradient(starting: .red, ending: .purple)!
        gradient.draw(in: NSRect(origin: .zero, size: size), angle: 0)
        image.unlockFocus()
        return NSColor(patternImage: image)
    }

    private func undoDrawing() {
        guard let last = drawingItems.popLast() else { return }
        redoItems.append(last)
        updateDrawingLayer()
    }

    private func redoDrawing() {
        guard let item = redoItems.popLast() else { return }
        drawingItems.append(item)
        updateDrawingLayer()
    }

    private func clearDrawings() {
        drawingItems.removeAll()
        redoItems.removeAll()
        updateDrawingLayer()
    }

    private func currentDraftItems() -> [SelectionDrawingItem] {
        guard let currentTool else { return [] }
        switch currentTool {
        case .pen:
            if drawingPoints.count > 1 {
                return [SelectionDrawingItem(kind: .stroke, points: drawingPoints, color: currentColor)]
            }
        case .rectangle:
            if let rect = currentDrawingRect() {
                return [SelectionDrawingItem(kind: .rectangle, rect: rect, color: currentColor)]
            }
        case .ellipse:
            if let rect = currentDrawingRect() {
                return [SelectionDrawingItem(kind: .ellipse, rect: rect, color: currentColor)]
            }
        case .text:
            // 文本由独立的编辑器视图处理，不需要在这里绘制
            break
        }
        return []
    }

    private func draw(item: SelectionDrawingItem) {
        item.color.setStroke()
        item.color.setFill()

        switch item.kind {
        case .stroke:
            let path = NSBezierPath()
            if let first = item.points.first {
                path.move(to: first)
                for point in item.points.dropFirst() {
                    path.line(to: point)
                }
            }
            path.lineWidth = 2
            path.stroke()
        case .rectangle:
            let path = NSBezierPath(rect: item.rect)
            path.lineWidth = 2
            path.stroke()
        case .ellipse:
            let path = NSBezierPath(ovalIn: item.rect)
            path.lineWidth = 2
            path.stroke()
        case .text:
            // 文本不在这里绘制，由 InteractiveTextView 负责显示
            // 这样避免重复绘制
            break
        }
    }
    
    private func updateHandlePositions() {
        guard let rect = selectionRect else { return }
        
        let positions: [HandlePosition: CGPoint] = [
            .topLeft: CGPoint(x: rect.minX, y: rect.maxY),
            .top: CGPoint(x: rect.midX, y: rect.maxY),
            .topRight: CGPoint(x: rect.maxX, y: rect.maxY),
            .left: CGPoint(x: rect.minX, y: rect.midY),
            .right: CGPoint(x: rect.maxX, y: rect.midY),
            .bottomLeft: CGPoint(x: rect.minX, y: rect.minY),
            .bottom: CGPoint(x: rect.midX, y: rect.minY),
            .bottomRight: CGPoint(x: rect.maxX, y: rect.minY)
        ]
        
        for (position, center) in positions {
            if let layer = handleLayers[position] {
                let handleRect = CGRect(
                    x: center.x - handleSize / 2,
                    y: center.y - handleSize / 2,
                    width: handleSize,
                    height: handleSize
                )
                layer.path = CGPath(ellipseIn: handleRect, transform: nil)
            }
        }
    }
    
    private func handleAt(point: CGPoint) -> HandlePosition? {
        guard let rect = selectionRect else { return nil }
        
        let positions: [HandlePosition: CGPoint] = [
            .topLeft: CGPoint(x: rect.minX, y: rect.maxY),
            .top: CGPoint(x: rect.midX, y: rect.maxY),
            .topRight: CGPoint(x: rect.maxX, y: rect.maxY),
            .left: CGPoint(x: rect.minX, y: rect.midY),
            .right: CGPoint(x: rect.maxX, y: rect.midY),
            .bottomLeft: CGPoint(x: rect.minX, y: rect.minY),
            .bottom: CGPoint(x: rect.midX, y: rect.minY),
            .bottomRight: CGPoint(x: rect.maxX, y: rect.minY)
        ]
        
        let hitTestRadius = handleSize + 4 // 稍大一点的点击区域
        
        for (position, center) in positions {
            let distance = hypot(point.x - center.x, point.y - center.y)
            if distance <= hitTestRadius {
                return position
            }
        }
        
        return nil
    }
    
    private func adjustSelection(handle: HandlePosition, to point: CGPoint) {
        guard var rect = selectionRect else { return }
        
        // 根据手柄位置调整矩形
        switch handle {
        case .topLeft:
            rect.size.width += rect.origin.x - point.x
            rect.size.height = point.y - rect.origin.y
            rect.origin.x = point.x
            
        case .top:
            rect.size.height = point.y - rect.origin.y
            
        case .topRight:
            rect.size.width = point.x - rect.origin.x
            rect.size.height = point.y - rect.origin.y
            
        case .left:
            rect.size.width += rect.origin.x - point.x
            rect.origin.x = point.x
            
        case .right:
            rect.size.width = point.x - rect.origin.x
            
        case .bottomLeft:
            rect.size.width += rect.origin.x - point.x
            rect.size.height += rect.origin.y - point.y
            rect.origin.x = point.x
            rect.origin.y = point.y
            
        case .bottom:
            rect.size.height += rect.origin.y - point.y
            rect.origin.y = point.y
            
        case .bottomRight:
            rect.size.width = point.x - rect.origin.x
            rect.size.height += rect.origin.y - point.y
            rect.origin.y = point.y
        }
        
        // 确保最小尺寸
        if rect.width < 10 { rect.size.width = 10 }
        if rect.height < 10 { rect.size.height = 10 }
        
        selectionRect = rect
        updateLayers()
    }
    
    private func cancelSelection() {
        state = .selecting
        selectionRect = nil
        startPoint = nil
        currentPoint = nil
        activeHandle = nil
        drawingItems.removeAll()
        redoItems.removeAll()
        drawingPoints.removeAll()
        drawingStart = nil
        drawingCurrent = nil
        isDrawing = false
        activeTextEditor?.removeFromSuperview()
        activeTextEditor = nil
        
        // 清理所有交互式文本视图
        for (_, textView) in interactiveTextViews {
            textView.removeFromSuperview()
        }
        interactiveTextViews.removeAll()
        
        hideHandles()
        updateLayers()
    }

    // MARK: - Drawing (不再使用draw方法，改用图层)
    
    override func draw(_ dirtyRect: NSRect) {
        // 所有绘制都通过 CALayer 完成
    }

    // MARK: - Public Methods
    
    func updateHandlers(onSelection: @escaping (CGRect) -> Void, onCancel: @escaping () -> Void) {
        self.onSelection = onSelection
        self.onCancel = onCancel
        // 重置绘制状态
        reset()
    }
    
    func reset() {
        state = .selecting
        startPoint = nil
        currentPoint = nil
        selectionRect = nil
        activeHandle = nil
        drawingItems.removeAll()
        redoItems.removeAll()
        drawingPoints.removeAll()
        drawingStart = nil
        drawingCurrent = nil
        isDrawing = false
        activeTextEditor?.removeFromSuperview()
        activeTextEditor = nil
        
        // 清理所有交互式文本视图
        for (_, textView) in interactiveTextViews {
            textView.removeFromSuperview()
        }
        interactiveTextViews.removeAll()
        
        hideHandles()
        updateLayers()
    }
    
    // MARK: - State Management
    
    func pin() {
        guard state == .selected else { return }
        state = .pinned
        hideHandles()
        updateLayers()
    }
    
    func unpin() {
        guard state == .pinned else { return }
        state = .selected
        showHandles()
        updateLayers()
    }
    
    func getSelectionRect() -> CGRect? {
        guard let rect = selectionRect else { return nil }
        // 转换为屏幕坐标
        return rect.offsetBy(dx: screenFrame.origin.x, dy: screenFrame.origin.y)
    }
}
// MARK: - Selection Toolbar View

final class SelectionToolbarView: NSView {
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onPin: (() -> Void)?
    var onCancel: (() -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onClear: (() -> Void)?
    var onTool: ((DrawingTool) -> Void)?
    var onColor: ((NSColor) -> Void)?
    var onTextChange: ((String) -> Void)?
    
    private let stackView = NSStackView()
    private var pinButton: NSButton!
    private var toolButtons: [DrawingTool: NSButton] = [:]
    private var isPinned: Bool = false
    var currentTool: DrawingTool? = nil {
        didSet {
            updateToolButtons()
        }
    }
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }
    
    private func setupView() {
        wantsLayer = true
        
        // 背景
        layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.95).cgColor
        layer?.cornerRadius = 8
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 8
        layer?.shadowOffset = CGSize(width: 0, height: -2)

        stackView.spacing = 6
        stackView.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        
        // 创建按钮
        let copyButton = createButton(title: "Copy", image: "doc.on.doc", action: #selector(copyAction))
        let saveButton = createButton(title: "Save", image: "arrow.down.circle", action: #selector(saveAction))
        pinButton = createButton(title: "Pin", image: "pin", action: #selector(pinAction))
        let cancelButton = createButton(title: "Cancel", image: "xmark.circle", action: #selector(cancelAction))

        let undoButton = createButton(title: "Undo", image: "arrow.uturn.backward", action: #selector(undoAction))
        let redoButton = createButton(title: "Redo", image: "arrow.uturn.forward", action: #selector(redoAction))
        let clearButton = createButton(title: "Clear", image: "trash", action: #selector(clearAction))

        let penButton = createToolButton(tool: .pen, image: "pencil.tip")
        let rectButton = createToolButton(tool: .rectangle, image: "rectangle")
        let ellipseButton = createToolButton(tool: .ellipse, image: "circle")
        let textButton = createToolButton(tool: .text, image: "textformat")

        updateToolButtons()
        
        // 配置 StackView
        stackView.orientation = .horizontal
        stackView.addArrangedSubview(copyButton)
        stackView.addArrangedSubview(saveButton)
        stackView.addArrangedSubview(pinButton)
        
        // 创建带约束的 spacer
        let spacer1 = createSpacer()
        stackView.addArrangedSubview(spacer1)
        
        stackView.addArrangedSubview(cancelButton)
        
        let spacer2 = createSpacer()
        stackView.addArrangedSubview(spacer2)
        
        stackView.addArrangedSubview(undoButton)
        stackView.addArrangedSubview(redoButton)
        stackView.addArrangedSubview(clearButton)
        
        let spacer3 = createSpacer()
        stackView.addArrangedSubview(spacer3)
        
        stackView.addArrangedSubview(penButton)
        stackView.addArrangedSubview(rectButton)
        stackView.addArrangedSubview(ellipseButton)
        stackView.addArrangedSubview(textButton)
        
        addSubview(stackView)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    
    private func createSpacer() -> NSView {
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        spacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 8).isActive = true
        return spacer
    }
    
    private func createButton(title: String, image: String?, action: Selector) -> NSButton {
        let button = NSButton()
        button.target = self
        button.action = action
        button.bezelStyle = .texturedSquare
        button.setButtonType(.momentaryPushIn)
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.translatesAutoresizingMaskIntoConstraints = false
        
        if let imageName = image {
            button.image = NSImage(systemSymbolName: imageName, accessibilityDescription: title)
            button.imagePosition = .imageOnly
            button.contentTintColor = .controlAccentColor
        } else {
            button.title = title
        }
        
        // 使用更低的优先级避免约束冲突
        let widthConstraint = button.widthAnchor.constraint(equalToConstant: 28)
        widthConstraint.priority = .defaultHigh
        widthConstraint.isActive = true
        
        let heightConstraint = button.heightAnchor.constraint(equalToConstant: 28)
        heightConstraint.priority = .defaultHigh
        heightConstraint.isActive = true
        
        return button
    }

    private func createToolButton(tool: DrawingTool, image: String) -> NSButton {
        let button = createButton(title: tool.rawValue, image: image, action: #selector(toolAction(_:)))
        button.tag = toolTag(tool)
        toolButtons[tool] = button
        return button
    }

    private func toolTag(_ tool: DrawingTool) -> Int {
        switch tool {
        case .pen: return 1
        case .rectangle: return 2
        case .ellipse: return 3
        case .text: return 4
        }
    }

    private func toolForTag(_ tag: Int) -> DrawingTool? {
        switch tag {
        case 1: return .pen
        case 2: return .rectangle
        case 3: return .ellipse
        case 4: return .text
        default: return nil
        }
    }
    
    private func updatePinButton() {
        let imageName = isPinned ? "pin.fill" : "pin"
        pinButton.image = NSImage(systemSymbolName: imageName, accessibilityDescription: "Pin")
    }

    private func updateToolButtons() {
        for (tool, button) in toolButtons {
            let isSelected = tool == currentTool
            button.contentTintColor = isSelected ? .controlAccentColor : .secondaryLabelColor
            button.layer?.backgroundColor = isSelected ? NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor : NSColor.clear.cgColor
            button.layer?.borderWidth = isSelected ? 1 : 0
            button.layer?.borderColor = isSelected ? NSColor.controlAccentColor.cgColor : NSColor.clear.cgColor
        }
    }
    
    @objc private func copyAction() {
        onCopy?()
    }
    
    @objc private func saveAction() {
        print("[SelectionToolbarView] Save button clicked")
        onSave?()
    }
    
    @objc private func pinAction() {
        isPinned.toggle()
        onPin?()
    }
    
    @objc private func cancelAction() {
        onCancel?()
    }

    @objc private func undoAction() {
        onUndo?()
    }

    @objc private func redoAction() {
        onRedo?()
    }

    @objc private func clearAction() {
        onClear?()
    }

    @objc private func toolAction(_ sender: NSButton) {
        guard let tool = toolForTag(sender.tag) else { return }
        currentTool = (currentTool == tool) ? nil : tool
        onTool?(tool)
    }

}
