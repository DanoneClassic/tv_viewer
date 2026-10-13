import Foundation

/// When a menu row is drawn selected (T8.1), and how that selection is shaped. Kept apart from
/// `MenuRowButtonStyle` so the rule is tested without SwiftUI.
struct MenuRowHighlight: Equatable {
    static let cornerRadius: Double = 4
    /// How far the selection reaches past the label on each side, like NSMenu's.
    static let horizontalInset: Double = 6
    static let verticalInset: Double = 3

    let isHovered: Bool
    let isPressed: Bool
    let isEnabled: Bool

    var isHighlighted: Bool { isEnabled && (isHovered || isPressed) }
}
