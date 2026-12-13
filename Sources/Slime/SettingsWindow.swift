import AppKit
import SlimeCore

/// Live sliders for every motion number. Feel is first. Reset restores the built-in defaults.
@MainActor
final class SettingsWindow {
    private let window: NSWindow
    private let form: SettingsForm

    init(params: SoftBodyParams, apply: @escaping (SoftBodyParams) -> Void) {
        form = SettingsForm(params: params)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = form
        form.autoresizingMask = [.width]
        form.frame.size.width = 420

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Slime Settings"
        window.contentView = scroll
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 360, height: 420)
        window.center()
        form.onChange = apply
    }

    func show(params: SoftBodyParams) {
        form.show(params)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

@MainActor
private final class SettingsForm: NSView {
    var onChange: (SoftBodyParams) -> Void = { _ in }

    private var params: SoftBodyParams
    private var updating = false
    private let intro: NSTextField
    private let reset = NSButton(title: "Reset", target: nil, action: nil)
    private var headings: [NSTextField] = []
    private var rows: [Row] = []

    private struct Row {
        let slider: TuningSlider
        let title: NSTextField
        let value: NSTextField
        let detail: NSTextField
        let control: NSSlider
    }

    init(params: SoftBodyParams) {
        self.params = params
        intro = Self.makeLabel(
            "Changes apply right away and stay after you quit.",
            size: 12,
            weight: .regular,
            color: .labelColor
        )
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 640))
        intro.maximumNumberOfLines = 2
        addSubview(intro)
        reset.target = self
        reset.action = #selector(resetPressed)
        reset.bezelStyle = .rounded
        addSubview(reset)

        for group in TuningSlider.Group.allCases {
            let heading = Self.makeLabel(group.heading, size: 13, weight: .semibold, color: .labelColor)
            let warning = Self.makeLabel(group.warning, size: 11, weight: .regular, color: .secondaryLabelColor)
            warning.maximumNumberOfLines = 2
            addSubview(heading)
            addSubview(warning)
            headings.append(heading)
            headings.append(warning)
            for slider in TuningSlider.all where slider.group == group {
                let title = Self.makeLabel(slider.title, size: 12, weight: .medium, color: .labelColor)
                let value = Self.makeLabel("", size: 12, weight: .regular, color: .secondaryLabelColor)
                value.alignment = .right
                value.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                let detail = Self.makeLabel(slider.detail, size: 11, weight: .regular, color: .secondaryLabelColor)
                detail.maximumNumberOfLines = 3
                let control = NSSlider(value: 0, minValue: 0, maxValue: 1, target: self, action: #selector(sliderMoved(_:)))
                control.tag = rows.count
                control.isContinuous = true
                addSubview(title)
                addSubview(value)
                addSubview(detail)
                addSubview(control)
                rows.append(Row(slider: slider, title: title, value: value, detail: detail, control: control))
            }
        }
        show(params)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    func show(_ params: SoftBodyParams) {
        updating = true
        self.params = params
        for row in rows {
            let value = row.slider.read(params)
            row.control.doubleValue = row.slider.fraction(for: value)
            row.value.stringValue = row.slider.label(for: value)
        }
        updating = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = max((superview?.bounds.width ?? bounds.width), 320)
        var y = 16.0
        let introHeight = Self.textHeight(intro.stringValue, width: width - 32, font: intro.font ?? NSFont.systemFont(ofSize: 12))
        intro.frame = NSRect(x: 16, y: y, width: width - 32, height: introHeight)
        y += introHeight + 10
        reset.frame = NSRect(x: 16, y: y, width: 88, height: 28)
        y += 42

        var headingIndex = 0
        var rowIndex = 0
        for group in TuningSlider.Group.allCases {
            let heading = headings[headingIndex]
            let warning = headings[headingIndex + 1]
            headingIndex += 2
            heading.frame = NSRect(x: 16, y: y, width: width - 32, height: 18)
            y += 20
            let warningHeight = Self.textHeight(warning.stringValue, width: width - 32, font: warning.font ?? NSFont.systemFont(ofSize: 11))
            warning.frame = NSRect(x: 16, y: y, width: width - 32, height: warningHeight)
            y += warningHeight + 8
            let count = TuningSlider.all.filter { $0.group == group }.count
            for _ in 0 ..< count {
                let row = rows[rowIndex]
                rowIndex += 1
                row.title.frame = NSRect(x: 16, y: y, width: width - 130, height: 16)
                row.value.frame = NSRect(x: width - 108, y: y, width: 92, height: 16)
                y += 18
                row.control.frame = NSRect(x: 16, y: y, width: width - 32, height: 24)
                y += 26
                let detailFont = row.detail.font ?? NSFont.systemFont(ofSize: 11)
                let detailHeight = Self.textHeight(row.detail.stringValue, width: width - 32, font: detailFont)
                row.detail.frame = NSRect(x: 16, y: y, width: width - 32, height: detailHeight)
                y += detailHeight + 12
            }
            y += 6
        }

        let size = NSSize(width: width, height: y + 12)
        if abs(frame.width - size.width) > 0.5 || abs(frame.height - size.height) > 0.5 {
            setFrameSize(size)
        }
    }

    @objc private func sliderMoved(_ sender: NSSlider) {
        guard !updating, sender.tag >= 0, sender.tag < rows.count else { return }
        let row = rows[sender.tag]
        let value = row.slider.value(forFraction: sender.doubleValue)
        row.slider.write(&params, value)
        let stored = row.slider.read(params)
        row.value.stringValue = row.slider.label(for: stored)
        onChange(params)
    }

    @objc private func resetPressed() {
        show(SoftBodyParams())
        onChange(params)
    }

    private static func makeLabel(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byWordWrapping
        field.maximumNumberOfLines = 1
        return field
    }

    private static func textHeight(_ text: String, width: CGFloat, font: NSFont) -> CGFloat {
        let bounds = (text as NSString).boundingRect(
            with: NSSize(width: width, height: 400),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        return max(16, ceil(bounds.height))
    }
}
