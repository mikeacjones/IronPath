import Foundation

// MARK: - Weight Field Model

/// What an editable weight text field does with each edit, kept apart from SwiftUI so it
/// can be tested without a view.
///
/// A field shows no grouping separators while it is edited, accepts only digits and the
/// device's decimal separator, and leaves the bound value untouched for text that is not a
/// weight. It is reformatted only when the field is committed, never under the cursor.
struct WeightFieldModel: Sendable {
    let load: EquipmentLoad

    enum Edit: Equatable, Sendable {
        /// The text is a weight, or empty: the bound value becomes this.
        case accept(Double?)
        /// The text is not a weight: the field puts back the text it had.
        case reject
    }

    /// The text to show for a bound weight.
    func text(for weight: Double?) -> String {
        weight.map(load.editableText) ?? ""
    }

    /// Judges the whole text after a keystroke or paste.
    func edit(_ text: String) -> Edit {
        if text.isEmpty { return .accept(nil) }

        let separator = load.decimalSeparator
        // A lone separator is the start of a decimal, not yet a weight.
        if text == separator { return .accept(nil) }

        var separators = 0
        for character in text {
            if String(character) == separator {
                separators += 1
            } else if !(character.isASCII && character.isNumber) {
                return .reject
            }
        }
        guard separators <= 1, let value = load.weight(from: text) else { return .reject }
        return .accept(value)
    }
}
