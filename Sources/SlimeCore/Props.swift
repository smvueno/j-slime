import Darwin
import Foundation

public enum PropShape: Equatable, Sendable {
    case glyph(Character)
    case heart
    case star(points: Int, innerRatio: Double)
    case drop
}

public enum PropColor: Sendable {
    case white, gold, pink, water
}

public struct Prop: Equatable, Sendable {
    public var shape: PropShape
    public var center: Vec2
    public var size: Double
    public var rotation: Double
    public var alpha: Double
    public var color: PropColor

    public init(
        shape: PropShape,
        center: Vec2,
        size: Double,
        rotation: Double,
        alpha: Double = 1,
        color: PropColor
    ) {
        self.shape = shape
        self.center = center
        self.size = size
        self.rotation = rotation
        self.alpha = alpha
        self.color = color
    }
}

public enum PropLayout {
  private static func frac(_ x: Double) -> Double {
    x - floor(x)
  }

  public static func props(
    kind: FaceKind,
    time t: Double,
    outline B: Box,
    face: FaceLayout,
    radius R: Double
  ) -> [Prop] {
    let top = B.maxY
    let cx = B.center.x
    let w = B.width
    let hx = B.maxX - 0.05 * R
    let hy = top + 0.15 * R

    switch kind {
    case .content, .happy, .wink, .putOut:
      return []

    case .confused:
      return [
        Prop(
          shape: .glyph("?"),
          center: Vec2(hx + 0.15 * R, hy + 0.10 * R + 0.06 * R * sin(3 * t)),
          size: 0.62 * R,
          rotation: -0.25 * sin(2 * t),
          color: .white
        ),
      ]

    case .surprised:
      return [
        Prop(
          shape: .glyph("!"),
          center: Vec2(hx + 0.10 * R, hy + 0.05 * R),
          size: 0.62 * R,
          rotation: -0.15,
          color: .white
        ),
      ]

    case .sleepy:
      return (0 ..< 3).map { i in
        let p = frac(0.45 * t + Double(i) / 3)
        return Prop(
          shape: .glyph("z"),
          center: Vec2(hx + 0.6 * R * p, hy + 0.9 * R * p),
          size: R * (0.24 + 0.24 * p),
          rotation: 0.2,
          alpha: sin(Double.pi * p),
          color: .white
        )
      }

    case .love:
      var hearts: [Prop] = []
      hearts.reserveCapacity(3)
      for i in 0 ..< 3 {
        let di = Double(i)
        let p = frac(0.6 * t + di / 3)
        let px = cx + (di - 1) * 0.6 * R + 0.1 * R * sin(3 * t + di)
        let py = top + 1.1 * R * p
        hearts.append(
          Prop(
            shape: .heart,
            center: Vec2(px, py),
            size: 0.24 * R,
            rotation: 0,
            alpha: sin(Double.pi * p),
            color: .pink
          )
        )
      }
      return hearts

    case .excited:
      return (0 ..< 4).map { i in
        let a = Double(i) * Double.pi / 2 + 0.9 * t
        return Prop(
          shape: .star(points: 4, innerRatio: 0.3),
          center: Vec2(cx + 0.6 * w * cos(a), top - 0.2 * R - 0.5 * R * sin(a)),
          size: 0.13 * R * (0.55 + 0.45 * sin(9 * t + 1.7 * Double(i))),
          rotation: 0,
          color: .gold
        )
      }

    case .ouch:
      let p = frac(0.7 * t)
      return [
        Prop(
          shape: .drop,
          center: Vec2(B.maxX - 0.14 * w, top - 0.05 * R - 0.22 * R * p),
          size: 0.17 * R,
          rotation: -0.18,
          alpha: min(1, 3 * (1 - p), 8 * p),
          color: .water
        ),
      ]

    case .determined:
      return [
        Prop(
          shape: .drop,
          center: Vec2(B.maxX - 0.14 * w, top - 0.05 * R - 0.02 * R * sin(3 * t)),
          size: 0.17 * R,
          rotation: -0.18,
          color: .water
        ),
      ]

    case .sad:
      let p = frac(0.55 * t)
      guard p < 0.85 else { return [] }
      return [
        Prop(
          shape: .drop,
          center: Vec2(
            face.right.x + 0.25 * face.eyeWidth,
            face.right.y - 0.4 * face.eyeHeight - 0.32 * R * p
          ),
          size: 0.34 * face.eyeWidth,
          rotation: 0,
          alpha: sin(Double.pi * p / 0.85),
          color: .water
        ),
      ]

    case .dizzy:
      return (0 ..< 3).map { i in
        let a = 4 * t + Double(i) * 2 * Double.pi / 3
        return Prop(
          shape: .star(points: 5, innerRatio: 0.45),
          center: Vec2(cx + 0.36 * w * cos(a), top + 0.12 * R - 0.16 * R * sin(a)),
          size: 0.1 * R,
          rotation: -a,
          color: .gold
        )
      }
    }
  }
}
