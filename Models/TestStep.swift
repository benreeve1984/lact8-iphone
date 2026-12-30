import Foundation

struct TestStep: Identifiable, Codable, Equatable {
    let id: UUID
    var stepNumber: Int
    var intensity: String = ""
    var heartRate: String = ""
    var lactate: String = ""

    init(id: UUID = UUID(), stepNumber: Int, intensity: String = "", heartRate: String = "", lactate: String = "") {
        self.id = id
        self.stepNumber = stepNumber
        self.intensity = intensity
        self.heartRate = heartRate
        self.lactate = lactate
    }

    /// Canonical intensity: watts, or km/h for speed and pace entries.
    /// Hard limits keep absurd pasted values out of the maths. They are far wider than the
    /// "looks like a typo" ranges, which only warn.
    var intensityValue: Double? {
        guard let value = NumberParser.intensity(intensity), (0.01...100_000).contains(value) else { return nil }
        return value
    }

    var heartRateValue: Int? {
        guard let value = NumberParser.integer(heartRate), (1...400).contains(value) else { return nil }
        return value
    }

    var lactateValue: Double? {
        guard let value = NumberParser.decimal(lactate), (0...60).contains(value) else { return nil }
        return value
    }

    var isValid: Bool {
        intensityValue != nil && heartRateValue != nil && lactateValue != nil
    }

    /// Valid, and the intensity is written the way the test's unit expects
    /// ("4:30" for pace, a plain number for everything else).
    func isValid(for unit: IntensityUnit) -> Bool {
        isValid && unit.accepts(intensity)
    }

    /// Nothing typed in any field.
    var isEmpty: Bool {
        [intensity, heartRate, lactate].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

/// A fully parsed step, ready for calculation and charting.
struct DataPoint: Identifiable, Equatable {
    let id: UUID
    let stepNumber: Int
    let intensity: Double
    let heartRate: Int
    let lactate: Double
}
