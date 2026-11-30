import Foundation

// MARK: - Weight Converter

/// Utility for formatting and converting weight values
struct WeightConverter {

    // MARK: - Formatting

    /// Format a weight value with its unit
    /// - Parameters:
    ///   - weight: The weight value to format
    ///   - unit: The unit of the weight
    ///   - includeUnit: Whether to include the unit symbol (default: true)
    ///   - decimalPlaces: Number of decimal places to show (default: auto-detect)
    /// - Returns: Formatted weight string (e.g., "100 lbs", "45.5 kg")
    static func format(
        _ weight: Double,
        unit: WeightUnit,
        includeUnit: Bool = true,
        decimalPlaces: Int? = nil,
        usesGrouping: Bool = true
    ) -> String {
        // Auto-detect decimal places if not specified
        let places: Int
        if let decimalPlaces = decimalPlaces {
            places = decimalPlaces
        } else {
            // Preserve common gym increments like 2.5 and 1.25 without trailing zeros.
            let roundedToHundredths = (weight * 100).rounded() / 100
            if roundedToHundredths.truncatingRemainder(dividingBy: 1) == 0 {
                places = 0
            } else if roundedToHundredths * 10 == (roundedToHundredths * 10).rounded() {
                places = 1
            } else {
                places = 2
            }
        }

        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = places
        formatter.maximumFractionDigits = places
        formatter.usesGroupingSeparator = usesGrouping

        let formattedNumber = formatter.string(from: NSNumber(value: weight)) ?? "\(weight)"

        if includeUnit {
            return "\(formattedNumber) \(unit.abbreviation)"
        } else {
            return formattedNumber
        }
    }

    // MARK: - Parsing

    /// Reads a weight typed by the user or produced by `format`, which is locale-aware
    /// ("1,000" or "52,5" depending on region). Plain "52.5" always works too.
    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let value = Double(trimmed) { return value }

        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        if let number = formatter.number(from: trimmed) { return number.doubleValue }

        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }
}

// MARK: - Helper for Formatting Weights

/// Global helper function for formatting weights (convenience wrapper)
/// - Parameters:
///   - weight: The weight value
///   - unit: The unit to use (default: pounds)
/// - Returns: Formatted weight string
func formatWeight(_ weight: Double, unit: WeightUnit = .pounds) -> String {
    WeightConverter.format(weight, unit: unit)
}
