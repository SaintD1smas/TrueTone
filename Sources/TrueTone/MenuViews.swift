import AppKit

let kMenuWidth: CGFloat = 268
/// Native menu items indent their text past the checkmark column; custom views
/// have to match it by hand or they sit visibly further left.
let kMenuTextInset: CGFloat = 21

/// Round `raw` to the nearest `step`, then clamp. Integer division toward zero
/// used to turn −30 K with a 50 K step into 0 instead of −50.
func snapSteppedValue(_ raw: Double, step: Int, min: Int, max: Int) -> Int {
    let v: Int
    if step > 1 {
        v = Int((raw / Double(step)).rounded(.toNearestOrAwayFromZero)) * step
    } else {
        v = Int(raw.rounded())
    }
    return Swift.min(Swift.max(v, min), max)
}

/// Top of the menu: app name + an on/off switch.
@MainActor
final class HeaderView: NSView {
    private let title = NSTextField(labelWithString: "TrueTone")
    private let subtitle = NSTextField(labelWithString: "external display")
    private let toggle = NSSwitch()
    var onToggle: ((Bool) -> Void)?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: kMenuWidth, height: 52))
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.frame = NSRect(x: kMenuTextInset, y: 27, width: 150, height: 18)
        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = .secondaryLabelColor
        subtitle.frame = NSRect(x: kMenuTextInset, y: 10, width: 170, height: 14)
        toggle.target = self
        toggle.action = #selector(changed)
        toggle.sizeToFit()
        toggle.frame.origin = NSPoint(x: kMenuWidth - kMenuTextInset - toggle.frame.width, y: 15)
        addSubview(title); addSubview(subtitle); addSubview(toggle)
    }
    required init?(coder: NSCoder) { nil }

    func set(on: Bool) { toggle.state = on ? .on : .off }
    func set(subtitle text: String) { subtitle.stringValue = text }
    @objc private func changed() { onToggle?(toggle.state == .on) }
}

/// The warning row. As a plain menu-item title it made the menu grow to fit the
/// longest message, and every fixed-width row below it then floated off-centre;
/// this pins the width and wraps instead.
@MainActor
final class ProblemView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let inset = kMenuTextInset

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: kMenuWidth, height: 32))
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 3
        addSubview(label)
    }
    required init?(coder: NSCoder) { nil }

    func set(_ message: String) {
        label.stringValue = "\u{26A0}\u{FE0E}  " + message
        let w = kMenuWidth - 2 * inset
        let h = ceil(label.attributedStringValue.boundingRect(
            with: NSSize(width: w, height: 200),
            options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        label.frame = NSRect(x: inset, y: 7, width: w, height: h)
        frame.size.height = h + 14
    }
}

/// The two things the warm↔cool scale points at. One description of the shapes,
/// used by the bar and by the legend rows above it, so the two can't drift apart.
enum ScaleMarker {
    /// Where the room light is, as a notch under the bar.
    case roomLight
    /// Where we've put the screen, as a pill on it.
    case screen

    /// Marker on the scale itself.
    ///
    /// `trusted` is false when the value behind the notch is not a colour
    /// measurement — a dark room, where the sensor reports noise. The notch is
    /// still drawn, muted: hiding it dropped the scale's warm-end anchor exactly
    /// when the room was at that end, and left the bar looking half-populated.
    func draw(atX centre: CGFloat, onBar bar: NSRect, trusted: Bool = true) {
        switch self {
        case .roomLight:
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: centre, y: bar.minY - 1))
            tri.line(to: NSPoint(x: centre - 4, y: bar.minY - 7))
            tri.line(to: NSPoint(x: centre + 4, y: bar.minY - 7))
            tri.close()
            (trusted ? NSColor.secondaryLabelColor : .tertiaryLabelColor).setFill()
            tri.fill()
        case .screen:
            let knob = NSRect(x: centre - 3, y: bar.minY - 3,
                              width: 6, height: bar.height + 6)
            let pill = NSBezierPath(roundedRect: knob, xRadius: 3, yRadius: 3)
            NSColor.labelColor.setFill()
            pill.fill()
            NSColor.windowBackgroundColor.setStroke()
            pill.lineWidth = 1.5
            pill.stroke()
        }
    }

    /// The same shape at legend size, leading the row that names it — the way it
    /// leads its position on the bar below.
    func drawGlyph(in rect: NSRect, active: Bool) {
        let ink: NSColor = active ? .secondaryLabelColor : .tertiaryLabelColor
        switch self {
        case .roomLight:
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: rect.midX, y: rect.maxY - 1))
            tri.line(to: NSPoint(x: rect.midX - 4.5, y: rect.maxY - 9))
            tri.line(to: NSPoint(x: rect.midX + 4.5, y: rect.maxY - 9))
            tri.close()
            ink.setFill()
            tri.fill()
        case .screen:
            let pillRect = NSRect(x: rect.midX - 3, y: rect.minY + 2, width: 6, height: rect.height - 4)
            let pill = NSBezierPath(roundedRect: pillRect, xRadius: 3, yRadius: 3)
            (active ? NSColor.labelColor : ink).setFill()
            pill.fill()
        }
    }
}

/// A legend marker at row size, dimmed when its reading is missing.
@MainActor
final class MarkerGlyphView: NSView {
    private let marker: ScaleMarker
    var isActive = true { didSet { needsDisplay = true } }

    init(_ marker: ScaleMarker) {
        self.marker = marker
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        marker.drawGlyph(in: bounds.insetBy(dx: 0.5, dy: 0.5), active: isActive)
    }
}

/// Warm↔cool scale showing where the room light is and where we've put the
/// screen. Replaces a swatch that was invisible whenever the tint was subtle.
///
/// Each marker gets a row above the bar that names it, wears the same shape, and
/// carries its own Kelvin value — a triangle and a pill with nothing but a
/// "light → screen" caption above them did not explain themselves.
@MainActor
final class ScaleView: NSView {
    private let roomGlyph = MarkerGlyphView(.roomLight)
    private let roomValue = NSTextField(labelWithString: "—")
    private let screenGlyph = MarkerGlyphView(.screen)
    private let screenValue = NSTextField(labelWithString: "—")
    private let detail = NSTextField(labelWithString: "")
    private var ambient: Double?
    private var ambientTrusted = true
    private var screen: Double?

    private let barRect = NSRect(x: kMenuTextInset, y: 40,
                                 width: kMenuWidth - 2 * kMenuTextInset, height: 8)

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: kMenuWidth, height: 106))
        let roomLabel = Self.layout(row: roomGlyph, named: "Room light", value: roomValue, at: 84)
        let screenLabel = Self.layout(row: screenGlyph, named: "Screen", value: screenValue, at: 62)
        for sub in [roomGlyph, roomValue, roomLabel, screenGlyph, screenValue, screenLabel] {
            addSubview(sub)
        }

        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.frame = NSRect(x: kMenuTextInset, y: 4,
                              width: kMenuWidth - 2 * kMenuTextInset, height: 14)
        addSubview(detail)
    }
    required init?(coder: NSCoder) { nil }

    private static func layout(row glyph: MarkerGlyphView, named caption: String,
                               value: NSTextField, at y: CGFloat) -> NSTextField {
        // The marker leads the row, the way it sits on the bar.
        let valueWidth: CGFloat = 64
        let valueX = kMenuWidth - kMenuTextInset - valueWidth
        glyph.frame = NSRect(x: kMenuTextInset, y: y + 1, width: 14, height: 15)
        let label = NSTextField(labelWithString: caption)
        label.font = .systemFont(ofSize: 12)
        label.frame = NSRect(x: glyph.frame.maxX + 2, y: y,
                             width: valueX - glyph.frame.maxX - 8, height: 16)
        value.font = .systemFont(ofSize: 12)
        value.textColor = .secondaryLabelColor
        value.alignment = .right
        value.frame = NSRect(x: valueX, y: y, width: valueWidth, height: 16)
        return label
    }

    /// `roomNote` stands in for the room-light value when the sensor has nothing
    /// usable to report — "too dark" explains the muted notch and the missing
    /// Kelvin figure, where a blank row just looked broken.
    func update(ambientK: Double?, screenK: Double?, roomNote: String?,
                trusted: Bool = true, detail text: String) {
        ambient = ambientK
        ambientTrusted = trusted
        screen = screenK
        // The notch keeps pointing at the raw value even when it is not trusted —
        // a dark room reads a few hundred Kelvin, which clamps it to the warm end,
        // and that is where the room is. Only the figure beside it needs a
        // measurement behind it.
        let named = trusted ? ambientK : nil
        roomGlyph.isActive = named != nil
        roomValue.stringValue = named.map { String(format: "%.0f K", $0) } ?? roomNote ?? "—"
        roomValue.textColor = named == nil ? .tertiaryLabelColor : .secondaryLabelColor
        screenGlyph.isActive = screenK != nil
        screenValue.stringValue = screenK.map { String(format: "%.0f K", $0) } ?? "—"
        screenValue.textColor = screenK == nil ? .tertiaryLabelColor : .secondaryLabelColor
        detail.stringValue = text
        needsDisplay = true
    }

    /// Position along the bar, laid out in mired so the spacing matches how the
    /// eye reads colour temperature (warm on the left).
    private func x(for cct: Double) -> CGFloat {
        let lo = 1_000_000.0 / 9000, hi = 1_000_000.0 / 2700    // mired bounds
        let m = min(max(1_000_000.0 / cct, lo), hi)
        let t = (hi - m) / (hi - lo)
        return barRect.minX + barRect.width * CGFloat(t)
    }

    override func draw(_ dirtyRect: NSRect) {
        let warm = NSColor(srgbRed: 1.00, green: 0.70, blue: 0.42, alpha: 1)
        let mid  = NSColor(srgbRed: 1.00, green: 0.98, blue: 0.95, alpha: 1)
        let cool = NSColor(srgbRed: 0.76, green: 0.85, blue: 1.00, alpha: 1)
        let path = NSBezierPath(roundedRect: barRect, xRadius: 4, yRadius: 4)
        NSGradient(colors: [warm, mid, cool],
                   atLocations: [0, 0.62, 1],
                   colorSpace: .sRGB)?.draw(in: path, angle: 0)
        NSColor.separatorColor.setStroke()
        path.lineWidth = 0.5
        path.stroke()

        if let a = ambient {
            ScaleMarker.roomLight.draw(atX: x(for: a), onBar: barRect, trusted: ambientTrusted)
        }
        if let s = screen { ScaleMarker.screen.draw(atX: x(for: s), onBar: barRect) }
    }
}

/// One labelled slider row. The three controls used to be three near-identical
/// classes; this is the single component they collapsed into.
@MainActor
final class SliderRow: NSView {
    private let caption: NSTextField
    private let value = NSTextField(labelWithString: "")
    private let slider: NSSlider
    private let format: (Int) -> String
    var onChange: ((Int) -> Void)?
    /// Snap the value to this increment (the trim slider moves in 50 K steps).
    var step = 1

    /// `bipolar` marks the neutral point. Hiding the accent fill would be the
    /// nicer answer — on a centred control a bar growing from the left edge reads
    /// as a quantity — but `trackFillColor` paints a dark bar whatever colour it
    /// is given, so instead the midpoint is ticked and the half-filled track
    /// reads as "middle of the range".
    ///
    /// `ends` is a pair of captions anchored to the slider's left and right
    /// (Night Shift's "Less Warm" / "More Warm"). A single left-aligned hint
    /// sat off-centre under a 0-centred knob.
    init(title: String, min: Double, max: Double,
         ends: (String, String)? = nil,
         bipolar: Bool = false,
         format: @escaping (Int) -> String) {
        self.caption = NSTextField(labelWithString: title)
        self.slider = NSSlider(value: min, minValue: min, maxValue: max, target: nil, action: nil)
        self.format = format
        let h: CGFloat = ends == nil ? 50 : 66
        super.init(frame: NSRect(x: 0, y: 0, width: kMenuWidth, height: h))

        let top = h - 20
        caption.font = .systemFont(ofSize: 12)
        caption.frame = NSRect(x: kMenuTextInset, y: top, width: 150, height: 16)
        value.font = .systemFont(ofSize: 12)
        value.textColor = .secondaryLabelColor
        value.alignment = .right
        value.frame = NSRect(x: kMenuWidth - kMenuTextInset - 96, y: top, width: 96, height: 16)
        slider.frame = NSRect(x: kMenuTextInset - 2, y: top - 26, width: kMenuWidth - 2 * kMenuTextInset + 4, height: 20)
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        if bipolar {
            slider.numberOfTickMarks = 3          // ends + the neutral midpoint
            slider.tickMarkPosition = .below
            slider.allowsTickMarkValuesOnly = false
        }
        slider.target = self
        slider.action = #selector(changed)
        addSubview(caption); addSubview(value); addSubview(slider)

        if let ends {
            let w: CGFloat = 90
            let y: CGFloat = 2
            let left = Self.endLabel(ends.0, alignment: .left)
            left.frame = NSRect(x: slider.frame.minX + 2, y: y, width: w, height: 13)
            let right = Self.endLabel(ends.1, alignment: .right)
            right.frame = NSRect(x: slider.frame.maxX - 2 - w, y: y, width: w, height: 13)
            addSubview(left); addSubview(right)
        }
    }
    required init?(coder: NSCoder) { nil }

    private static func endLabel(_ text: String, alignment: NSTextAlignment) -> NSTextField {
        let t = NSTextField(labelWithString: text)
        t.font = .systemFont(ofSize: 10)
        t.textColor = .tertiaryLabelColor
        t.alignment = alignment
        return t
    }

    private func snapped(_ raw: Double) -> Int {
        snapSteppedValue(raw, step: step,
                         min: Int(slider.minValue.rounded()),
                         max: Int(slider.maxValue.rounded()))
    }

    func set(_ v: Int) {
        let s = snapped(Double(v))
        slider.doubleValue = Double(s)
        value.stringValue = format(s)
    }
    func setEnabled(_ on: Bool) {
        slider.isEnabled = on
        caption.textColor = on ? .labelColor : .tertiaryLabelColor
        value.textColor = on ? .secondaryLabelColor : .tertiaryLabelColor
    }
    /// Rows are labelled after the panel is known, which can happen later than
    /// the menu is built — the display may still be waking up.
    func setTitle(_ title: String) {
        caption.stringValue = title
        slider.setAccessibilityLabel(title)
    }
    @objc private func changed() {
        let v = snapped(slider.doubleValue)
        slider.doubleValue = Double(v)
        value.stringValue = format(v)
        onChange?(v)
    }
}
