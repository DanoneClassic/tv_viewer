import Testing
@testable import CastPresentation

/// T8.1: a menu row lights up like a native menu item while the pointer is on it or it is pressed,
/// and never while it is disabled.
@Suite struct MenuRowHighlightTests {
    @Test(arguments: [
        (true, false, true, true),
        (false, true, true, true),
        (true, true, true, true),
        (false, false, true, false),
        (true, false, false, false),
        (true, true, false, false),
    ])
    func aRowIsHighlightedWhenHoveredOrPressedAndEnabled(hovered: Bool, pressed: Bool, enabled: Bool, highlighted: Bool) {
        #expect(MenuRowHighlight(isHovered: hovered, isPressed: pressed, isEnabled: enabled).isHighlighted == highlighted)
    }

    /// NSMenu's selection: a small corner radius, the label kept where it was (the highlight
    /// reaches into the margin instead).
    @Test func theHighlightUsesTheMenuSelectionMetrics() {
        #expect(MenuRowHighlight.cornerRadius == 4)
        #expect(MenuRowHighlight.horizontalInset == 6)
        #expect(MenuRowHighlight.verticalInset == 3)
    }
}
