import SwiftUI
import CoreData

final class NewTestViewModel: ObservableObject {

    enum FieldKind: Hashable {
        case intensity, heartRate, lactate
    }

    enum FieldState {
        case empty, ok, invalid, unlikely
    }

    private static let editingKey = "draftIsEditingSavedTest"

    @Published var currentTest: LactateTest {
        didSet {
            guard currentTest != oldValue else { return }
            DraftStore.save(currentTest, to: defaults)
        }
    }

    /// True when the form holds a previously saved test, so saving replaces it.
    @Published private(set) var isEditingSavedTest: Bool {
        didSet { defaults.set(isEditingSavedTest, forKey: Self.editingKey) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let draft = DraftStore.load(from: defaults) {
            self.currentTest = draft
            self.isEditingSavedTest = defaults.bool(forKey: Self.editingKey)
        } else {
            self.currentTest = Self.makeFreshTest()
            self.isEditingSavedTest = false
        }
    }

    static func makeFreshTest() -> LactateTest {
        let sport = AppSettings.sport
        var test = LactateTest(testDate: Date(), testType: sport)
        test.intensityUnit = AppSettings.unit(for: sport)
        test.steps = (1...5).map { TestStep(stepNumber: $0) }
        return test
    }

    // MARK: - Editing

    var unit: IntensityUnit { currentTest.unit }

    func setSport(_ sport: LactateTest.TestType) {
        guard sport != currentTest.testType else { return }
        var test = currentTest
        let current = test.unit
        test.testType = sport
        // Once values are typed, keep their unit if the new sport allows it, so
        // 200 W never quietly turns into 200 km/h.
        let keepsUnit = test.steps.contains { !$0.intensity.trimmingCharacters(in: .whitespaces).isEmpty }
            && IntensityUnit.options(for: sport).contains(current)
        test.intensityUnit = keepsUnit ? current : AppSettings.unit(for: sport)
        currentTest = test
    }

    func setUnit(_ unit: IntensityUnit) {
        let old = self.unit
        guard unit != old else { return }
        var test = currentTest
        // Speed and pace are the same measurement, so carry typed values across.
        if old.dimension == .speed, unit.dimension == .speed {
            for i in test.steps.indices where old.accepts(test.steps[i].intensity) {
                if let value = test.steps[i].intensityValue {
                    test.steps[i].intensity = unit.entryText(for: value)
                }
            }
        }
        test.intensityUnit = unit
        currentTest = test
    }

    @discardableResult
    func addStep() -> TestStep {
        let newStep = TestStep(stepNumber: currentTest.steps.count + 1,
                               intensity: suggestedNextIntensity ?? "")
        currentTest.steps.append(newStep)
        return newStep
    }

    var canDeleteSteps: Bool {
        currentTest.steps.count > ThresholdConstants.minimumStepsRequired
    }

    func deleteStep(id: UUID) {
        guard canDeleteSteps, let index = currentTest.steps.firstIndex(where: { $0.id == id }) else { return }
        currentTest.steps.remove(at: index)
        for i in currentTest.steps.indices {
            currentTest.steps[i].stepNumber = i + 1
        }
    }

    /// Starts a blank test, discarding whatever was in the form.
    func reset() {
        isEditingSavedTest = false
        currentTest = Self.makeFreshTest()
        DraftStore.clear(from: defaults)
    }

    /// Picks up changed defaults (sport, unit, today's date) while the form is still blank.
    func refreshIfUntouched() {
        guard !isEditingSavedTest, !currentTest.hasContent else { return }
        let fresh = Self.makeFreshTest()
        guard fresh.testType != currentTest.testType
                || fresh.unit != currentTest.unit
                || !Calendar.current.isDate(fresh.testDate, inSameDayAs: currentTest.testDate)
                || currentTest.steps.count != fresh.steps.count else { return }
        currentTest = fresh
    }

    /// Loads a saved test into the form so its data can be corrected.
    func load(_ test: LactateTest) {
        // Already editing this test: keep the edits in progress.
        if isEditingSavedTest, currentTest.id == test.id { return }
        var editable = test
        if editable.steps.count < ThresholdConstants.minimumStepsRequired {
            for number in (editable.steps.count + 1)...ThresholdConstants.minimumStepsRequired {
                editable.steps.append(TestStep(stepNumber: number))
            }
        }
        editable.intensityUnit = test.unit
        currentTest = editable
        isEditingSavedTest = true
    }

    /// Drops the edit in progress when its saved test has been deleted, so it cannot
    /// come back on the next save. Pass nil when every test was deleted.
    func discardEditing(ofDeleted ids: Set<UUID>?) {
        guard isEditingSavedTest else { return }
        if let ids, !ids.contains(currentTest.id) { return }
        reset()
    }

    /// When the last two steps follow a fixed increment, offer the next value.
    var suggestedNextIntensity: String? {
        let entries = currentTest.steps.map(\.intensity).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard entries.count == currentTest.steps.count, entries.count >= 2,
              !entries.contains(where: { $0.contains(":") }),
              let previous = NumberParser.decimal(entries[entries.count - 2]),
              let last = NumberParser.decimal(entries[entries.count - 1]) else { return nil }
        let increment = last - previous
        guard increment > 0 else { return nil }
        let next = ((last + increment) * 100).rounded() / 100
        return next == next.rounded() ? String(format: "%.0f", next) : String(next)
    }

    // MARK: - Status

    var completeStepCount: Int { currentTest.validSteps.count }

    var canAnalyze: Bool { currentTest.canCalculateThresholds }

    var statusMessage: String {
        let needed = ThresholdConstants.minimumStepsRequired
        let complete = completeStepCount
        let skipped = currentTest.incompleteSteps.map { String($0.stepNumber) }
        if !skipped.isEmpty, complete >= needed {
            return "\(complete) complete · step\(skipped.count == 1 ? "" : "s") \(skipped.joined(separator: ", ")) unfinished and left out"
        }
        if complete >= needed {
            return "\(complete) complete steps"
        }
        let missing = needed - complete
        return "\(missing) more complete step\(missing == 1 ? "" : "s") needed"
    }

    func state(of kind: FieldKind, in step: TestStep) -> FieldState {
        let unit = self.unit
        switch kind {
        case .intensity:
            if step.intensity.trimmingCharacters(in: .whitespaces).isEmpty { return .empty }
            guard unit.accepts(step.intensity), let value = step.intensityValue else { return .invalid }
            if let range = unit.plausibleRange, !range.contains(value) { return .unlikely }
            return .ok
        case .heartRate:
            if step.heartRate.trimmingCharacters(in: .whitespaces).isEmpty { return .empty }
            guard let value = step.heartRateValue else { return .invalid }
            return (30...250).contains(value) ? .ok : .unlikely
        case .lactate:
            if step.lactate.trimmingCharacters(in: .whitespaces).isEmpty { return .empty }
            guard let value = step.lactateValue else { return .invalid }
            return (0.3...30).contains(value) ? .ok : .unlikely
        }
    }

    // MARK: - Analysis and saving

    /// The test as it will be saved: blank rows dropped, thresholds calculated.
    func analyzedTest() -> LactateTest {
        var test = currentTest
        test.steps = test.steps.filter { !$0.isEmpty }
        for i in test.steps.indices {
            test.steps[i].stepNumber = i + 1
        }
        test.intensityUnit = unit
        // Only a new test picks up today's settings. An older test keeps what was known then.
        if !isEditingSavedTest {
            test.stageMinutes = test.stageMinutes ?? AppSettings.stageLengthMinutes
            test.bodyWeightKg = test.bodyWeightKg ?? AppSettings.bodyWeight
        }
        test.notes = test.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        test.customSportName = test.customSportName.trimmingCharacters(in: .whitespacesAndNewlines)
        test.recalculateThresholds()
        return test
    }

    func save(_ test: LactateTest, context: NSManagedObjectContext) throws {
        try TestStore.save(test, in: context)
        AppSettings.rememberUnit(test.unit, for: test.testType)
        reset()
    }
}
