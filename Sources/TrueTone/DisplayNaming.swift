import AppKit
import CoreGraphics

/// What the menu calls the monitor it is driving.
///
/// The app was written against exactly one panel, a Xiaomi "Mi Monitor", and the
/// menu said "Mi brightness" because of it — a label baked into the source. The
/// name now comes from the display itself, so a second person's desk reads
/// correctly instead of inheriting the first one's hardware.
enum DisplayNaming {
    /// Words macOS appends to the vendor's model name. Dropped so the panel and
    /// its percentage still fit on one row: "P27u-20 brightness  74 %" is a
    /// sentence, "Mi Monitor brightness  74 %" is a run-on.
    static let genericSuffixes = [" Monitor", " Display", " Screen", " LCD"]

    /// Used when macOS reports no name at all.
    static let genericName = "Display"
    /// Placeholder subtitle while nothing is plugged in.
    static let genericSubtitle = "external display"

    /// Longest name that still leaves room for the value beside it: "U2720Q
    /// brightness" fits the caption's 150 pt, "DELL U2720Q" does not and falls back.
    static let maxNameLength = 8

    /// "Mi Monitor" → "Mi", "Studio Display" → "Studio", "P27u-20" → "P27u-20".
    /// A name that is nothing *but* the generic word ("Monitor") keeps it.
    static func shortName(_ rawName: String) -> String {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return genericName }
        for suffix in genericSuffixes where name.hasSuffix(suffix) {
            let stem = name.dropLast(suffix.count).trimmingCharacters(in: .whitespaces)
            return stem.isEmpty ? name : stem
        }
        return name
    }

    /// Title of the manual backlight slider.
    static func brightnessTitle(for rawName: String?) -> String {
        guard let rawName else { return "\(genericName) brightness" }
        let name = shortName(rawName)
        guard name != genericName, name.count <= maxNameLength else {
            return "\(genericName) brightness"
        }
        return "\(name) brightness"
    }

    /// The first external display's own name, or nil when nothing is attached.
    static func externalDisplayName() -> String? {
        for screen in NSScreen.screens where !isBuiltin(screen) {
            let name = screen.localizedName.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return name }
        }
        return nil
    }

    private static func isBuiltin(_ screen: NSScreen) -> Bool {
        guard let number = screen.deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return false }
        return CGDisplayIsBuiltin(number.uint32Value) != 0
    }
}
