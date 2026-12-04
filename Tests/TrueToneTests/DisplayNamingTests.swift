import Testing
@testable import TrueTone

/// The menu names the panel it is driving, and that name comes from macOS — so it
/// is arithmetic on strings rather than a constant, and worth pinning. The label
/// has to survive a model name longer than the row can print.

@Test func genericWordsAreTrimmedFromTheName() {
    #expect(DisplayNaming.shortName("Mi Monitor") == "Mi")
    #expect(DisplayNaming.shortName("Studio Display") == "Studio")
    #expect(DisplayNaming.shortName("P27u-20") == "P27u-20")
    #expect(DisplayNaming.shortName("  U2720Q  ") == "U2720Q")
}

@Test func aNameThatIsOnlyTheGenericWordKeepsIt() {
    #expect(DisplayNaming.shortName("Monitor") == "Monitor")
    #expect(DisplayNaming.shortName("") == DisplayNaming.genericName)
    #expect(DisplayNaming.shortName("   ") == DisplayNaming.genericName)
}

@Test func theSliderIsNamedAfterThePanel() {
    #expect(DisplayNaming.brightnessTitle(for: "Mi Monitor") == "Mi brightness")
    #expect(DisplayNaming.brightnessTitle(for: "P27u-20") == "P27u-20 brightness")
    #expect(DisplayNaming.brightnessTitle(for: "Studio Display") == "Studio brightness")
}

@Test func longOrUnknownNamesFallBackToTheGenericLabel() {
    #expect(DisplayNaming.brightnessTitle(for: nil) == "Display brightness")
    #expect(DisplayNaming.brightnessTitle(for: "  ") == "Display brightness")
    // 22 characters — it would run into the right-aligned percentage.
    #expect(DisplayNaming.brightnessTitle(for: "DELL U2720Q UltraSharp") == "Display brightness")
}
