import Foundation

struct LactateTest: Identifiable, Codable, Equatable {
    var id: UUID
    var testDate: Date
    var testType: TestType = .cycling
    var steps: [TestStep] = []
    var lt1Intensity: Double?
    var lt1HeartRate: Int?
    var lt1Lactate: Double?
    var lt2Intensity: Double?
    var lt2HeartRate: Int?
    var lt2Lactate: Double?
    var notes: String = ""
    var customSportName: String = ""

    // Added in 1.2. Optional so tests saved by 1.0 still decode.
    var intensityUnit: IntensityUnit?
    var stageMinutes: Int?
    var bodyWeightKg: Double?

    init(id: UUID = UUID(), testDate: Date, testType: TestType = .cycling) {
        self.id = id
        self.testDate = testDate
        self.testType = testType
    }

    enum TestType: String, CaseIterable, Codable {
        case cycling = "Cycling"
        case running = "Running"
        case other = "Other"

        var displayName: String {
            return self.rawValue
        }

        var icon: String {
            switch self {
            case .cycling: return "bicycle"
            case .running: return "figure.run"
            case .other: return "figure.mixed.cardio"
            }
        }
    }

    /// The unit this test was recorded in. Tests from 1.0 fall back to the sport's default.
    var unit: IntensityUnit {
        intensityUnit ?? IntensityUnit.defaultUnit(for: testType)
    }

    /// Sport label, using the athlete's own name for "Other" when they gave one.
    var sportName: String {
        let custom = customSportName.trimmingCharacters(in: .whitespacesAndNewlines)
        if testType == .other, !custom.isEmpty { return custom }
        return testType.rawValue
    }

    var validSteps: [TestStep] {
        let unit = self.unit
        return steps.filter { $0.isValid(for: unit) }
    }

    /// Rows with something typed in them that cannot be used, so are left out of the analysis.
    var incompleteSteps: [TestStep] {
        let unit = self.unit
        return steps.filter { !$0.isEmpty && !$0.isValid(for: unit) }
    }

    /// Complete steps, sorted from easiest to hardest.
    var points: [DataPoint] {
        let unit = self.unit
        return steps.compactMap { step -> DataPoint? in
            guard step.isValid(for: unit),
                  let intensity = step.intensityValue,
                  let heartRate = step.heartRateValue,
                  let lactate = step.lactateValue else { return nil }
            return DataPoint(id: step.id, stepNumber: step.stepNumber,
                             intensity: intensity, heartRate: heartRate, lactate: lactate)
        }
        .sorted { $0.intensity < $1.intensity }
    }

    var canCalculateThresholds: Bool {
        validSteps.count >= ThresholdConstants.minimumStepsRequired
    }

    /// True once the athlete has typed anything worth keeping.
    var hasContent: Bool {
        steps.contains { !$0.isEmpty } || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var lt1: ThresholdPoint? {
        guard let intensity = lt1Intensity, let heartRate = lt1HeartRate, let lactate = lt1Lactate else { return nil }
        return ThresholdPoint(intensity: intensity, heartRate: heartRate, lactate: lactate)
    }

    var lt2: ThresholdPoint? {
        guard let intensity = lt2Intensity, let heartRate = lt2HeartRate, let lactate = lt2Lactate else { return nil }
        return ThresholdPoint(intensity: intensity, heartRate: heartRate, lactate: lactate)
    }

    /// Recomputes both thresholds from the current steps.
    mutating func recalculateThresholds() {
        let result = ThresholdCalculator().calculate(from: validSteps)
        lt1Intensity = result.lt1?.intensity
        lt1HeartRate = result.lt1?.heartRate
        lt1Lactate = result.lt1?.lactate
        lt2Intensity = result.lt2?.intensity
        lt2HeartRate = result.lt2?.heartRate
        lt2Lactate = result.lt2?.lactate
    }
}
