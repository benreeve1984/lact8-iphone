import Foundation

/// The unit an athlete records step intensity in.
///
/// Whatever the unit, intensity is held internally as a "harder is higher" number:
/// watts for power, km/h for speed *and* pace. Pace is only a way of typing and
/// displaying speed, so thresholds, charts and zones never need to care about it.
enum IntensityUnit: String, Codable, CaseIterable, Identifiable {
    case watts
    case kmh
    case pace
    case custom

    var id: String { rawValue }

    enum Dimension: String {
        case power, speed, custom
    }

    /// Tests are only comparable over time when they share a dimension.
    var dimension: Dimension {
        switch self {
        case .watts: return .power
        case .kmh, .pace: return .speed
        case .custom: return .custom
        }
    }

    /// Short symbol shown after a value.
    var symbol: String {
        switch self {
        case .watts: return "W"
        case .kmh: return "km/h"
        case .pace: return "/km"
        case .custom: return ""
        }
    }

    /// Name shown in pickers.
    var title: String {
        switch self {
        case .watts: return "Power (W)"
        case .kmh: return "Speed (km/h)"
        case .pace: return "Pace (min/km)"
        case .custom: return "Other"
        }
    }

    /// Column heading for the intensity value.
    var columnTitle: String {
        switch self {
        case .watts: return "Power"
        case .kmh: return "Speed"
        case .pace: return "Pace"
        case .custom: return "Intensity"
        }
    }

    var placeholder: String {
        switch self {
        case .watts: return "W"
        case .kmh: return "km/h"
        case .pace: return "m:ss"
        case .custom: return "value"
        }
    }

    /// Values outside this range are almost certainly typos. Canonical units.
    var plausibleRange: ClosedRange<Double>? {
        switch self {
        case .watts: return 30...2500
        case .kmh, .pace: return 3...45
        case .custom: return nil
        }
    }

    /// Whether an entry is written in this unit's format. Pace must be "m:ss"; a bare
    /// "5" in a pace field or "5:00" in a watts field would otherwise be silently misread.
    func accepts(_ text: String) -> Bool {
        let hasColon = text.contains(":")
        return self == .pace ? hasColon : !hasColon
    }

    /// Text to type for a canonical value, used when converting between speed and pace.
    func entryText(for value: Double) -> String {
        switch self {
        case .pace: return Self.paceString(fromSpeed: value)
        case .kmh: return String(format: "%.1f", value)
        default: return value == value.rounded() ? String(format: "%.0f", value) : String(value)
        }
    }

    static func defaultUnit(for sport: LactateTest.TestType) -> IntensityUnit {
        switch sport {
        case .cycling: return .watts
        case .running: return .kmh
        case .other: return .watts
        }
    }

    static func options(for sport: LactateTest.TestType) -> [IntensityUnit] {
        switch sport {
        case .cycling: return [.watts, .kmh]
        case .running: return [.kmh, .pace, .watts]
        case .other: return [.watts, .kmh, .pace, .custom]
        }
    }

    // MARK: - Formatting

    /// Formats a canonical intensity value without its unit symbol.
    func format(_ value: Double) -> String {
        guard value.isFinite else { return "–" }
        switch self {
        case .watts:
            return String(format: "%.0f", value)
        case .kmh:
            return String(format: "%.1f", value)
        case .pace:
            return Self.paceString(fromSpeed: value)
        case .custom:
            return value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.1f", value)
        }
    }

    func formatWithUnit(_ value: Double) -> String {
        symbol.isEmpty ? format(value) : "\(format(value)) \(symbol)"
    }

    /// Formats a zone range. A zero lower bound reads as "up to".
    func formatRange(lower: Double, upper: Double) -> String {
        let low = max(0, lower)
        let high = max(low, upper)
        if low <= 0 {
            return self == .pace ? "slower than \(format(high))" : "below \(format(high))"
        }
        return "\(format(low))–\(format(high))"
    }

    /// Formats a zone with no ceiling.
    func formatOpenRange(lower: Double) -> String {
        self == .pace ? "faster than \(format(lower))" : "above \(format(lower))"
    }

    /// Describes a change between two canonical values, e.g. "+12 W" or "8 s/km faster".
    func formatDelta(from old: Double, to new: Double) -> String {
        switch self {
        case .pace:
            guard old > 0, new > 0 else { return "–" }
            let seconds = Int((3600 / new - 3600 / old).rounded())
            if seconds == 0 { return "no change" }
            return "\(abs(seconds)) s/km \(seconds < 0 ? "faster" : "slower")"
        default:
            let delta = new - old
            let magnitude = format(abs(delta))
            let zero = format(0)
            if magnitude == zero { return "no change" }
            let sign = delta > 0 ? "+" : "−"
            return symbol.isEmpty ? "\(sign)\(magnitude)" : "\(sign)\(magnitude) \(symbol)"
        }
    }

    /// Converts speed in km/h to a "m:ss" pace per km.
    static func paceString(fromSpeed speed: Double) -> String {
        guard speed > 0, speed.isFinite else { return "–" }
        let totalSeconds = Int((3600 / speed).rounded())
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

/// Lenient parsing of what athletes actually type: decimal commas, stray spaces, and "m:ss" pace.
enum NumberParser {

    static func decimal(_ text: String) -> Double? {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    static func integer(_ text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Int(cleaned) { return value }
        // Accept "150.0" style values (e.g. pasted or imported data).
        if let value = decimal(cleaned), value == value.rounded(), abs(value) < 100_000 {
            return Int(value)
        }
        return nil
    }

    /// Parses an intensity entry into its canonical value.
    /// "4:30" is read as a pace per km and converted to km/h; anything else is a plain number.
    static func intensity(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.contains(":") else {
            guard let value = decimal(cleaned), value > 0 else { return nil }
            return value
        }

        let parts = cleaned.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let minutes = Int(parts[0]), minutes >= 0,
              let seconds = decimal(String(parts[1])), seconds >= 0, seconds < 60 else {
            return nil
        }
        let totalSeconds = Double(minutes) * 60 + seconds
        guard totalSeconds > 0 else { return nil }
        return 3600 / totalSeconds
    }
}
