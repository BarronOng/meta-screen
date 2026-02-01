import SwiftUI

enum DrawingTool: String, CaseIterable {
    case pen
    case rectangle
    case ellipse
    case text
}

struct DrawingItem: Identifiable {
    enum Kind {
        case stroke
        case rectangle
        case ellipse
        case text
    }

    let id = UUID()
    var kind: Kind
    var points: [CGPoint] = []
    var rect: CGRect = .zero
    var color: Color
    var text: String = ""
}

struct DrawingCanvasView: View {
    @Binding var items: [DrawingItem]
    @Binding var redoItems: [DrawingItem]
    @Binding var currentColor: Color
    @Binding var currentTool: DrawingTool
    @Binding var textValue: String
    @Binding var canvasSize: CGSize

    @State private var currentPoints: [CGPoint] = []
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, _ in
                for item in items {
                    render(item, context: context)
                }

                renderCurrent(context: context)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        handleDragChanged(value.location)
                    }
                    .onEnded { _ in
                        handleDragEnded()
                    }
            )
            .onAppear {
                canvasSize = proxy.size
            }
            .onChange(of: proxy.size) { oldValue, newValue in
                canvasSize = newValue
            }
        }
        .allowsHitTesting(true)
    }

    private func handleDragChanged(_ point: CGPoint) {
        switch currentTool {
        case .pen:
            currentPoints.append(point)
        case .rectangle, .ellipse:
            if dragStart == nil { dragStart = point }
            dragCurrent = point
        case .text:
            if dragStart == nil { dragStart = point }
        }
    }

    private func handleDragEnded() {
        switch currentTool {
        case .pen:
            if currentPoints.count > 1 {
                let item = DrawingItem(kind: .stroke, points: currentPoints, color: currentColor)
                commit(item)
            }
            currentPoints.removeAll()
        case .rectangle:
            if let rect = currentDragRect() {
                let item = DrawingItem(kind: .rectangle, rect: rect, color: currentColor)
                commit(item)
            }
            dragStart = nil
            dragCurrent = nil
        case .ellipse:
            if let rect = currentDragRect() {
                let item = DrawingItem(kind: .ellipse, rect: rect, color: currentColor)
                commit(item)
            }
            dragStart = nil
            dragCurrent = nil
        case .text:
            if let origin = dragStart {
                let text = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    let rect = CGRect(origin: origin, size: CGSize(width: 1, height: 1))
                    let item = DrawingItem(kind: .text, rect: rect, color: currentColor, text: text)
                    commit(item)
                }
            }
            dragStart = nil
        }
    }

    private func commit(_ item: DrawingItem) {
        items.append(item)
        redoItems.removeAll()
    }

    private func render(_ item: DrawingItem, context: GraphicsContext) {
        switch item.kind {
        case .stroke:
            var path = Path()
            addPoints(item.points, to: &path)
            context.stroke(path, with: .color(item.color), lineWidth: 2)
        case .rectangle:
            let path = Path(item.rect)
            context.stroke(path, with: .color(item.color), lineWidth: 2)
        case .ellipse:
            let path = Path(ellipseIn: item.rect)
            context.stroke(path, with: .color(item.color), lineWidth: 2)
        case .text:
            let text = Text(item.text).foregroundColor(item.color).font(.system(size: 16))
            context.draw(text, at: item.rect.origin)
        }
    }

    private func renderCurrent(context: GraphicsContext) {
        switch currentTool {
        case .pen:
            var currentPath = Path()
            addPoints(currentPoints, to: &currentPath)
            context.stroke(currentPath, with: .color(currentColor), lineWidth: 2)
        case .rectangle:
            if let rect = currentDragRect() {
                let path = Path(rect)
                context.stroke(path, with: .color(currentColor), lineWidth: 2)
            }
        case .ellipse:
            if let rect = currentDragRect() {
                let path = Path(ellipseIn: rect)
                context.stroke(path, with: .color(currentColor), lineWidth: 2)
            }
        case .text:
            if let origin = dragStart {
                let text = Text(textValue).foregroundColor(currentColor).font(.system(size: 16))
                context.draw(text, at: origin)
            }
        }
    }

    private func currentDragRect() -> CGRect? {
        guard let start = dragStart, let current = dragCurrent else { return nil }
        return CGRect(
            x: min(start.x, current.x),
            y: min(start.y, current.y),
            width: abs(current.x - start.x),
            height: abs(current.y - start.y)
        )
    }

    private func addPoints(_ points: [CGPoint], to path: inout Path) {
        guard let first = points.first else { return }
        path.move(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
    }
}
