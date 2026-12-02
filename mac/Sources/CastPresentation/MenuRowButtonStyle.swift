import SwiftUI

/// A menu item (T8.1): the row fills its width and, under the pointer, gets the accent-coloured
/// rounded selection with a white label and symbol, as NSMenu draws it. A disabled row stays plain.
/// The selection reaches into the margin, so the label stays aligned with the rest of the menu.
public struct MenuRowButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        MenuRow(configuration: configuration)
    }

    private struct MenuRow: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let highlight = MenuRowHighlight(isHovered: isHovered, isPressed: configuration.isPressed, isEnabled: isEnabled)
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(SelectedLabel(isSelected: highlight.isHighlighted))
                .padding(.horizontal, MenuRowHighlight.horizontalInset)
                .padding(.vertical, MenuRowHighlight.verticalInset)
                .background(
                    RoundedRectangle(cornerRadius: MenuRowHighlight.cornerRadius, style: .continuous)
                        .fill(highlight.isHighlighted ? Color.accentColor : Color.clear))
                .contentShape(Rectangle())
                .padding(.horizontal, -MenuRowHighlight.horizontalInset)
                .onHover { isHovered = $0 }
        }
    }

    /// White text and symbols on the selection; otherwise the row keeps the style it was given
    /// (primary, or secondary for quiet rows such as Quit).
    private struct SelectedLabel: ViewModifier {
        let isSelected: Bool

        func body(content: Content) -> some View {
            if isSelected {
                content.foregroundStyle(.white)
            } else {
                content
            }
        }
    }
}
