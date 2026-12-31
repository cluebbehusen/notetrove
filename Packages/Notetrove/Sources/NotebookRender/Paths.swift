public import CoreGraphics
public import NotebookFormat

extension CGPoint {
    public init(_ point: PagePoint) {
        self.init(x: point.x, y: point.y)
    }
}

extension PagePoint {
    public init(_ point: CGPoint) {
        self.init(x: point.x, y: point.y)
    }
}

extension CGRect {
    public init(_ rect: PageRect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

extension CGPath {
    public static func make(_ data: PathData) -> CGPath {
        let path = CGMutablePath()
        for element in data.elements {
            switch element {
            case .move(let point): path.move(to: CGPoint(point))
            case .line(let point): path.addLine(to: CGPoint(point))
            case .quadratic(let control, let end): path.addQuadCurve(to: CGPoint(end), control: CGPoint(control))
            case .cubic(let first, let second, let end):
                path.addCurve(to: CGPoint(end), control1: CGPoint(first), control2: CGPoint(second))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

extension PathData {
    init(_ path: CGPath) {
        var elements: [Element] = []
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            func point(_ index: Int) -> PagePoint {
                PagePoint(element.points[index])
            }
            switch element.type {
            case .moveToPoint: elements.append(.move(point(0)))
            case .addLineToPoint: elements.append(.line(point(0)))
            case .addQuadCurveToPoint: elements.append(.quadratic(point(0), point(1)))
            case .addCurveToPoint: elements.append(.cubic(point(0), point(1), point(2)))
            case .closeSubpath: elements.append(.close)
            @unknown default: break
            }
        }
        self.init(elements)
    }
}
