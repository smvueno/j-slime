import AppKit
import ApplicationServices
import SlimeCore

/// The Dock's frame in global Cocoa points, or nil when Accessibility is off or the list can't be read.
@MainActor
enum DockAX {
    /// Looking the Dock up through Launch Services stalls the main thread.
    /// The process stays up, so the id is kept until a read fails.
    private static var dockProcess: pid_t?

    /// `petX` is where he is sitting. Icon sizes are read only when the pointer
    /// is near him. A shake at the far end of the bar used to widen the solid
    /// on every poll, and that width was treated as the Dock moving.
    static func frame(around petX: Double?) -> Box? {
        guard AXIsProcessTrusted() else { return nil }
        guard let pid = dockProcess ?? lookupDockProcess() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        guard let list = listChild(of: app) else {
            dockProcess = nil
            return nil
        }
        dockProcess = pid
        guard let position = cgPoint(list, kAXPositionAttribute as String),
              let size = cgSize(list, kAXSizeAttribute as String),
              size.width >= 1, size.height >= 1
        else { return nil }
        guard let primaryHeight = NSScreen.screens.first?.frame.height, primaryHeight > 0 else { return nil }
        let resting = DockMath.cocoaFrame(
            axPosition: Vec2(Double(position.x), Double(position.y)),
            axSize: Vec2(Double(size.width), Double(size.height)),
            primaryScreenHeight: Double(primaryHeight)
        )
        guard let petX else { return resting }
        let mouse = NSEvent.mouseLocation
        let near = abs(Double(mouse.x) - petX) <= SlimeMind.watchReach
            && mouse.y >= resting.minY - 40 && mouse.y <= resting.maxY + 100
        guard near else { return resting }
        return spreadHorizontally(resting, list: list, primaryHeight: primaryHeight)
    }

    private static func lookupDockProcess() -> pid_t? {
        let pid = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.dock"
        ).first?.processIdentifier
        dockProcess = pid
        return pid
    }

    /// Magnified icons stick out past the resting Dock. Widen the solid to that span
    /// and keep the resting top, so he is pushed sideways and not popped upward.
    private static func spreadHorizontally(_ resting: Box, list: AXUIElement, primaryHeight: Double) -> Box {
        var minX = resting.minX
        var maxX = resting.maxX
        for child in children(of: list) {
            guard let position = cgPoint(child, kAXPositionAttribute as String),
                  let size = cgSize(child, kAXSizeAttribute as String),
                  size.width > 1, size.height > 1, size.width < 280, size.height < 220
            else { continue }
            let frame = DockMath.cocoaFrame(
                axPosition: Vec2(Double(position.x), Double(position.y)),
                axSize: Vec2(Double(size.width), Double(size.height)),
                primaryScreenHeight: primaryHeight
            )
            guard frame.maxY > resting.minY - 30, frame.minY < resting.maxY + 120 else { continue }
            minX = min(minX, frame.minX)
            maxX = max(maxX, frame.maxX)
        }
        return Box(minX: minX, minY: resting.minY, maxX: maxX, maxY: resting.maxY)
    }

    /// The Dock's icon strip. If recent apps add a second list, the larger one is the Dock.
    private static func listChild(of element: AXUIElement) -> AXUIElement? {
        let lists = children(of: element).filter { role(of: $0) == (kAXListRole as String) }
        if let best = largest(lists) { return best }
        var nested: [AXUIElement] = []
        for child in children(of: element) {
            nested.append(contentsOf: children(of: child).filter { role(of: $0) == (kAXListRole as String) })
        }
        return largest(nested)
    }

    private static func largest(_ lists: [AXUIElement]) -> AXUIElement? {
        lists.max { area($0) < area($1) }
    }

    private static func area(_ element: AXUIElement) -> CGFloat {
        guard let size = cgSize(element, kAXSizeAttribute as String) else { return 0 }
        return size.width * size.height
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw) == .success,
              let raw,
              CFGetTypeID(raw) == CFArrayGetTypeID()
        else { return [] }
        let array = raw as! NSArray
        var result: [AXUIElement] = []
        result.reserveCapacity(array.count)
        for item in array {
            let object = item as AnyObject
            guard CFGetTypeID(object) == AXUIElementGetTypeID() else { continue }
            result.append(object as! AXUIElement)
        }
        return result
    }

    private static func role(of element: AXUIElement) -> String? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &raw) == .success else { return nil }
        return raw as? String
    }

    private static func cgPoint(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        guard let value = axValue(element, attribute), AXValueGetType(value) == .cgPoint else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    private static func cgSize(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        guard let value = axValue(element, attribute), AXValueGetType(value) == .cgSize else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }

    private static func axValue(_ element: AXUIElement, _ attribute: String) -> AXValue? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success,
              let raw,
              CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        return (raw as! AXValue)
    }
}

func cocoaBox(_ rect: CGRect) -> Box {
    Box(
        minX: Double(rect.minX),
        minY: Double(rect.minY),
        maxX: Double(rect.maxX),
        maxY: Double(rect.maxY)
    )
}
