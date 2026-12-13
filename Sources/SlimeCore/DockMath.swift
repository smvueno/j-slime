public enum DockMath {
    public static func cocoaFrame(axPosition: Vec2, axSize: Vec2, primaryScreenHeight: Double) -> Box {
        let minX = axPosition.x
        let maxX = axPosition.x + axSize.x
        let minY = primaryScreenHeight - (axPosition.y + axSize.y)
        let maxY = primaryScreenHeight - axPosition.y
        return Box(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    public static func fallbackFrame(screen: Box, visible: Box, defaultWidth: Double = 640) -> Box? {
        let gap = visible.minY - screen.minY
        guard gap > 0 else { return nil }
        let cx = (screen.minX + screen.maxX) / 2
        let half = defaultWidth / 2
        return Box(minX: cx - half, minY: screen.minY, maxX: cx + half, maxY: screen.minY + gap)
    }

    public static func screenIndex(of dock: Box, screens: [Box]) -> Int? {
        let c = dock.center
        for (i, s) in screens.enumerated() where s.contains(c) {
            return i
        }
        return nil
    }

    /// How far his belly tucks into the Dock. Shallow enough that the resting
    /// base stays visible, still enough that he reads as sitting on it.
    public static func sink(radius: Double) -> Double {
        min(max(radius * 0.08, 2), 4)
    }

    public static func shape(frame: Box, radius: Double) -> DockShape {
        DockShape(box: frame, cornerRadius: 18, sink: sink(radius: radius))
    }
}