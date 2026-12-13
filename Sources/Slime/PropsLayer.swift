import AppKit
import CoreGraphics
import CoreText
import QuartzCore
import SlimeCore

/// Floating glyphs, hearts, stars and drops above the Metal slime layer.
@MainActor
final class PropsLayer: CALayer {
    private struct DropParts {
        let container: CALayer
        let gradient: CAGradientLayer
        let mask: CAShapeLayer
        let stroke: CAShapeLayer
        let highlight: CAShapeLayer
    }

    private var shapePool: [CAShapeLayer] = []
    private var dropPool: [DropParts] = []
    private var glyphCache: [Character: CGPath] = [:]
    private var drawnProps: [Prop] = []
    private var drawnOrigin = Vec2.zero

    override init() {
        super.init()
        isOpaque = false
        backgroundColor = nil
        // Wide storage so these marks are not an 8-bit layer over the video.
        contentsFormat = .RGBA16Float
        actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
            "hidden": NSNull(),
            "sublayers": NSNull(),
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func update(_ props: [Prop], origin: Vec2) {
        if props == drawnProps, origin == drawnOrigin { return }
        drawnProps = props
        drawnOrigin = origin

        var shapeIndex = 0
        var dropIndex = 0

        for prop in props where prop.alpha > 0.001 {
            let localX = prop.center.x - origin.x
            let localY = prop.center.y - origin.y
            let size = CGFloat(prop.size)

            switch prop.shape {
            case .drop:
                let parts = dropPart(at: dropIndex)
                dropIndex += 1
                configureDrop(parts, x: localX, y: localY, size: size, rotation: prop.rotation, alpha: prop.alpha)

            case .glyph, .heart, .star:
                let layer = shapePart(at: shapeIndex)
                shapeIndex += 1
                configureShape(
                    layer,
                    prop: prop,
                    x: localX,
                    y: localY,
                    size: size,
                    rotation: prop.rotation,
                    alpha: prop.alpha
                )
            }
        }

        for i in shapeIndex ..< shapePool.count {
            shapePool[i].isHidden = true
        }
        for i in dropIndex ..< dropPool.count {
            dropPool[i].container.isHidden = true
        }
    }

    private func shapePart(at index: Int) -> CAShapeLayer {
        while shapePool.count <= index {
            let layer = CAShapeLayer()
            layer.isHidden = true
            layer.contentsScale = contentsScale
            layer.actions = [
                "path": NSNull(),
                "bounds": NSNull(),
                "position": NSNull(),
                "transform": NSNull(),
                "opacity": NSNull(),
                "fillColor": NSNull(),
                "strokeColor": NSNull(),
                "lineWidth": NSNull(),
                "hidden": NSNull(),
            ]
            addSublayer(layer)
            shapePool.append(layer)
        }
        return shapePool[index]
    }

    private func dropPart(at index: Int) -> DropParts {
        while dropPool.count <= index {
            let container = CALayer()
            container.isHidden = true
            container.actions = [
                "position": NSNull(),
                "transform": NSNull(),
                "opacity": NSNull(),
                "hidden": NSNull(),
            ]
            let mask = CAShapeLayer()
            mask.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]
            let gradient = CAGradientLayer()
            gradient.colors = [
                cgColor(hex: 0xF0FAFF),
                cgColor(hex: 0x6FB8FF),
            ]
            gradient.startPoint = CGPoint(x: 0.5, y: 1)
            gradient.endPoint = CGPoint(x: 0.5, y: 0)
            gradient.actions = ["bounds": NSNull(), "position": NSNull(), "frame": NSNull()]
            let stroke = CAShapeLayer()
            stroke.fillColor = nil
            stroke.strokeColor = CGColor(red: 25 / 255, green: 55 / 255, blue: 105 / 255, alpha: 0.5)
            stroke.actions = ["path": NSNull(), "lineWidth": NSNull(), "bounds": NSNull(), "position": NSNull()]
            let highlight = CAShapeLayer()
            highlight.fillColor = CGColor(gray: 1, alpha: 0.95)
            highlight.strokeColor = nil
            highlight.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull(), "transform": NSNull()]

            container.addSublayer(gradient)
            container.addSublayer(stroke)
            container.addSublayer(highlight)
            gradient.mask = mask

            addSublayer(container)
            dropPool.append(DropParts(container: container, gradient: gradient, mask: mask, stroke: stroke, highlight: highlight))
        }
        return dropPool[index]
    }

    private func configureShape(
        _ layer: CAShapeLayer,
        prop: Prop,
        x: Double,
        y: Double,
        size: CGFloat,
        rotation: Double,
        alpha: Double
    ) {
        layer.isHidden = false
        layer.contentsScale = contentsScale

        let path: CGPath

        switch prop.shape {
        case .glyph(let character):
            path = glyphPath(for: character, size: size)
            layer.fillColor = CGColor(gray: 1, alpha: 1)
            layer.strokeColor = CGColor(red: 12 / 255, green: 12 / 255, blue: 18 / 255, alpha: 0.65)
            layer.lineWidth = 0.2 * size

        case .heart:
            path = heartPath(size: size)
            layer.fillColor = cgColor(hex: 0xFF6F9F)
            layer.strokeColor = nil
            layer.lineWidth = 0

        case let .star(points, innerRatio):
            path = starPath(
                points: points,
                outerRadius: size,
                innerRadius: size * CGFloat(innerRatio),
                rotation: 0
            )
            layer.fillColor = cgColor(hex: 0xFFE27A)
            layer.strokeColor = nil
            layer.lineWidth = 0

        case .drop:
            return
        }

        let bounds = path.boundingBox
        layer.path = path
        layer.bounds = bounds
        layer.position = CGPoint(x: x, y: y)
        layer.transform = transform(rotation: rotation, bounds: bounds)
        layer.opacity = Float(alpha)
    }

    private func configureDrop(
        _ parts: DropParts,
        x: Double,
        y: Double,
        size: CGFloat,
        rotation: Double,
        alpha: Double
    ) {
        let raw = teardropPath(size: size)
        let (path, bounds) = pathCenteredOnOrigin(raw)

        parts.container.isHidden = false
        parts.container.bounds = bounds
        parts.container.position = CGPoint(x: x, y: y)
        parts.container.transform = transform(rotation: rotation, bounds: bounds)
        parts.container.opacity = Float(alpha)

        let sublayerOrigin = CGPoint(x: bounds.midX, y: bounds.midY)

        parts.mask.path = path
        parts.mask.bounds = bounds
        parts.mask.position = sublayerOrigin

        parts.gradient.bounds = bounds
        parts.gradient.position = sublayerOrigin

        parts.stroke.path = path
        parts.stroke.bounds = bounds
        parts.stroke.position = sublayerOrigin
        parts.stroke.lineWidth = max(0.8, 0.08 * size)

        let highlightCenter = CGPoint(x: -0.24 * size, y: -0.2 * size)
        let highlightRect = CGRect(
            x: highlightCenter.x - 0.11 * size,
            y: highlightCenter.y - 0.2 * size,
            width: 0.22 * size,
            height: 0.4 * size
        )
        parts.highlight.path = CGPath(ellipseIn: highlightRect, transform: nil)
        parts.highlight.bounds = highlightRect
        parts.highlight.position = highlightCenter
        parts.highlight.setAffineTransform(CGAffineTransform(rotationAngle: 0.35))
    }

    private func pathCenteredOnOrigin(_ path: CGPath) -> (path: CGPath, bounds: CGRect) {
        let box = path.boundingBox
        var translate = CGAffineTransform(translationX: -box.midX, y: -box.midY)
        let centered = path.copy(using: &translate) ?? path
        return (centered, centered.boundingBox)
    }

    private func transform(rotation: Double, bounds: CGRect) -> CATransform3D {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, center.x, center.y, 0)
        t = CATransform3DRotate(t, CGFloat(rotation), 0, 0, 1)
        t = CATransform3DTranslate(t, -center.x, -center.y, 0)
        return t
    }

    private func glyphPath(for character: Character, size: CGFloat) -> CGPath {
        if let cached = glyphCache[character] {
            let scale = size / 1000
            var transform = CGAffineTransform(scaleX: scale, y: scale)
            return cached.copy(using: &transform) ?? cached
        }

        let fontSize = 1000.0 as CGFloat
        let base = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let font = NSFont(descriptor: descriptor, size: fontSize) ?? base
        let ctFont = CTFontCreateWithFontDescriptor(font.fontDescriptor as CTFontDescriptor, fontSize, nil)
        var unichar = Array(String(character).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: unichar.count)
        CTFontGetGlyphsForCharacters(ctFont, &unichar, &glyphs, unichar.count)
        guard let glyphPath = CTFontCreatePathForGlyph(ctFont, glyphs[0], nil) else {
            return CGMutablePath()
        }

        let box = glyphPath.boundingBox
        let centered = CGMutablePath()
        var translate = CGAffineTransform(
            translationX: -box.midX,
            y: -box.midY
        )
        if let shifted = glyphPath.copy(using: &translate) {
            centered.addPath(shifted)
        }
        glyphCache[character] = centered
        var scale = CGAffineTransform(scaleX: CGFloat(size) / fontSize, y: CGFloat(size) / fontSize)
        return centered.copy(using: &scale) ?? centered
    }

    private func heartPath(size: CGFloat) -> CGPath {
        let s = size
        let p0 = CGPoint(x: 0, y: -0.38 * s)
        let c1a = CGPoint(x: -0.95 * s, y: 0.18 * s)
        let c2a = CGPoint(x: -0.45 * s, y: 0.88 * s)
        let p1 = CGPoint(x: 0, y: 0.32 * s)
        let c1b = CGPoint(x: 0.45 * s, y: 0.88 * s)
        let c2b = CGPoint(x: 0.95 * s, y: 0.18 * s)

        let path = CGMutablePath()
        path.move(to: p0)
        path.addCurve(to: p1, control1: c1a, control2: c2a)
        path.addCurve(to: p0, control1: c1b, control2: c2b)
        path.closeSubpath()
        return path
    }

    private func starPath(points n: Int, outerRadius: CGFloat, innerRadius: CGFloat, rotation: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let count = n * 2
        for i in 0 ..< count {
            let radius = (i % 2 == 0) ? outerRadius : innerRadius
            let angle = rotation + .pi / 2 + CGFloat(i) * .pi / CGFloat(n)
            let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if i == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }

    private func teardropPath(size s: CGFloat) -> CGPath {
        let canvas = CGMutablePath()
        canvas.move(to: CGPoint(x: 0, y: -s))
        canvas.addCurve(
            to: CGPoint(x: s * 0.62, y: s * 0.3),
            control1: CGPoint(x: s * 0.12, y: -s * 0.55),
            control2: CGPoint(x: s * 0.62, y: -s * 0.12)
        )
        canvas.addArc(
            center: CGPoint(x: 0, y: s * 0.3),
            radius: s * 0.62,
            startAngle: 0,
            endAngle: .pi,
            clockwise: false
        )
        canvas.addCurve(
            to: CGPoint(x: 0, y: -s),
            control1: CGPoint(x: -s * 0.62, y: -s * 0.12),
            control2: CGPoint(x: -s * 0.12, y: -s * 0.55)
        )
        canvas.closeSubpath()
        var flip = CGAffineTransform(scaleX: 1, y: -1)
        return canvas.copy(using: &flip) ?? canvas
    }

    private func cgColor(hex: UInt32) -> CGColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        return CGColor(red: r, green: g, blue: b, alpha: 1)
    }
}
