import XCTest
import CoreData
@testable import Lact8

/// Regressions for issues found in the pre-release review of 1.2.
final class ReviewRegressionTests: XCTestCase {

    private func makeTest(unit: IntensityUnit = .watts, _ rows: [(String, String, String)]) -> LactateTest {
        var test = LactateTest(testDate: Date(), testType: unit == .pace ? .running : .cycling)
        test.intensityUnit = unit
        test.steps = rows.enumerated().map {
            TestStep(stepNumber: $0.offset + 1, intensity: $0.element.0, heartRate: $0.element.1, lactate: $0.element.2)
        }
        test.recalculateThresholds()
        return test
    }

    // MARK: - 1.0 stores with repeated ids

    func testRepair_givesTestsSharingAnIdTheirOwn() throws {
        let context = PersistenceController(inMemory: true).container.viewContext
        let sharedID = UUID()

        // What 1.0 wrote: a new record per save, all carrying the form's one id.
        for (offset, notes) in ["first", "second", "third"].enumerated() {
            var test = LactateTest(id: sharedID, testDate: Date(timeIntervalSince1970: Double(offset) * 86_400))
            test.notes = notes
            let entity = TestEntity(context: context)
            entity.testId = sharedID
            entity.testDate = test.testDate
            entity.testType = test.testType.rawValue
            entity.testData = try JSONEncoder().encode(test)
        }
        try context.save()

        XCTAssertEqual(TestStore.repairDuplicateIDs(in: context), 2)
        XCTAssertEqual(TestStore.repairDuplicateIDs(in: context), 0, "Running again changes nothing")

        let entities = try context.fetch(TestEntity.fetchRequest())
        XCTAssertEqual(entities.count, 3, "No test is removed")
        XCTAssertEqual(Set(entities.compactMap(\.testId)).count, 3)
        for entity in entities {
            XCTAssertEqual(entity.decodedTest?.id, entity.testId, "Record and payload agree")
        }
        XCTAssertEqual(Set(entities.compactMap { $0.decodedTest?.notes }), ["first", "second", "third"])

        // Deleting one now leaves the others alone.
        let second = try XCTUnwrap(entities.first { $0.decodedTest?.notes == "second" })
        let target = try XCTUnwrap(TestStore.existingEntity(for: try XCTUnwrap(second.testId), in: context))
        XCTAssertEqual(target.decodedTest?.notes, "second")
        try TestStore.delete(target, in: context)
        XCTAssertEqual(Set(try context.fetch(TestEntity.fetchRequest()).compactMap { $0.decodedTest?.notes }), ["first", "third"])
    }

    // MARK: - Units

    func testUnits_rejectEntriesWrittenInTheWrongFormat() {
        let pace = TestStep(stepNumber: 1, intensity: "4:30", heartRate: "150", lactate: "1.8")
        let bare = TestStep(stepNumber: 1, intensity: "4.30", heartRate: "150", lactate: "1.8")
        XCTAssertTrue(pace.isValid(for: .pace))
        XCTAssertFalse(bare.isValid(for: .pace), "A bare number is not a pace")
        XCTAssertFalse(pace.isValid(for: .watts), "A pace is not a power")
        XCTAssertFalse(pace.isValid(for: .kmh))
        XCTAssertTrue(bare.isValid(for: .kmh))

        let test = makeTest(unit: .pace, [("6:00", "120", "1.0"), ("5", "130", "1.1"), ("5:00", "140", "1.2"),
                                          ("4:30", "150", "2.0"), ("4:00", "165", "4.5")])
        XCTAssertEqual(test.points.count, 4)
        XCTAssertEqual(test.incompleteSteps.map(\.stepNumber), [2])
        XCTAssertTrue(TestAnalysis(test: test).qualityNotes.contains { $0.id == "incomplete" })
    }

    func testUnits_extremeValuesAreRejectedNotCrashed() {
        let huge = TestStep(stepNumber: 1, intensity: "200", heartRate: "9223372036854775807", lactate: "1.8")
        XCTAssertNil(huge.heartRateValue)
        XCTAssertNil(TestStep(stepNumber: 1, intensity: "1e300", heartRate: "150", lactate: "1").intensityValue)
        XCTAssertNil(TestStep(stepNumber: 1, intensity: "0.0000000001", heartRate: "150", lactate: "1").intensityValue)
        XCTAssertNil(TestStep(stepNumber: 1, intensity: "200", heartRate: "150", lactate: "1e9").lactateValue)
        XCTAssertEqual(IntensityUnit.pace.format(0.01), "6000:00")
    }

    func testViewModel_switchingSpeedAndPaceConvertsValues() {
        let suite = "lact8.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = NewTestViewModel(defaults: defaults)
        model.setSport(.running)
        model.setUnit(.kmh)
        model.currentTest.steps[0].intensity = "12"
        model.setUnit(.pace)
        XCTAssertEqual(model.currentTest.steps[0].intensity, "5:00")
        model.setUnit(.kmh)
        XCTAssertEqual(model.currentTest.steps[0].intensity, "12.0")

        // Changing sport with values typed keeps their unit where the sport allows it.
        model.setUnit(.watts)
        model.currentTest.steps[0].intensity = "200"
        model.setSport(.cycling)
        XCTAssertEqual(model.unit, .watts)
    }

    // MARK: - Thresholds

    func testDmax_doesNotInventLT2WhenCurveBendsTheWrongWay() {
        let test = makeTest([("100", "110", "1.0"), ("150", "125", "1.1"), ("200", "140", "4.5"),
                             ("250", "155", "4.6"), ("300", "170", "4.7")])
        XCTAssertEqual(test.lt1Intensity, 150)
        XCTAssertNil(test.lt2Intensity, "Every point after LT1 sits above the chord")
        let insight = TestAnalysis(test: test).takeaways.first { $0.id == "no-lt2" }
        XCTAssertTrue(insight?.detail.contains("do not bend") ?? false)
    }

    func testDmax_straightLineHasNoLT2() {
        let test = makeTest([("100", "110", "1.0"), ("150", "125", "1.5"), ("200", "140", "2.0"),
                             ("250", "155", "2.5"), ("300", "170", "3.0")])
        XCTAssertEqual(test.lt1Intensity, 100)
        XCTAssertNil(test.lt2Intensity)
    }

    // MARK: - Editing and deleting

    func testViewModel_reopeningTheSameEditKeepsChanges_andDeletionDropsIt() {
        let suite = "lact8.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let saved = SampleData.makeTests()[0]
        let model = NewTestViewModel(defaults: defaults)
        model.load(saved)
        model.currentTest.steps[0].lactate = "1.4"
        model.load(saved)
        XCTAssertEqual(model.currentTest.steps[0].lactate, "1.4", "Edits in progress survive")

        model.discardEditing(ofDeleted: [UUID()])
        XCTAssertTrue(model.isEditingSavedTest, "Another test being deleted changes nothing")
        model.discardEditing(ofDeleted: [saved.id])
        XCTAssertFalse(model.isEditingSavedTest)
        XCTAssertNotEqual(model.currentTest.id, saved.id)
        XCTAssertNil(DraftStore.load(from: defaults))
    }

    func testViewModel_editingAnOldTestKeepsItsMissingMetadata() {
        let suite = "lact8.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        var legacy = SampleData.makeTests()[0]
        legacy.stageMinutes = nil
        legacy.bodyWeightKg = nil
        let model = NewTestViewModel(defaults: defaults)
        model.load(legacy)
        let analyzed = model.analyzedTest()
        XCTAssertNil(analyzed.stageMinutes)
        XCTAssertNil(analyzed.bodyWeightKg)
    }

    // MARK: - Sample data

    func testSampleData_addingTwiceKeepsEdits_andRemovalLeavesRealTests() throws {
        let context = PersistenceController(inMemory: true).container.viewContext
        try SampleData.insert(into: context)

        var edited = SampleData.makeTests()[0]
        edited.notes = "my edit"
        try TestStore.save(edited, in: context)
        let real = makeTest([("100", "110", "1.0"), ("150", "125", "1.1"), ("200", "140", "2.0")])
        try TestStore.save(real, in: context)

        try SampleData.insert(into: context)
        XCTAssertEqual(try context.count(for: TestEntity.fetchRequest()), 7)
        XCTAssertEqual(try TestStore.existingEntity(for: edited.id, in: context)?.decodedTest?.notes, "my edit")

        try SampleData.removeAll(from: context)
        let left = try context.fetch(TestEntity.fetchRequest())
        XCTAssertEqual(left.map(\.testId), [real.id])
    }

    // MARK: - Export and zones

    func testCSV_labelsTheRawUnitForPaceTests() {
        let running = SampleData.makeTests()[5]
        let lines = DataExportManager.csv(for: [running]).split(separator: "\n").map(String.init)
        XCTAssertTrue(lines[0].contains("intensity_unit"))
        XCTAssertTrue(lines[1].contains(",pace,1,10,km/h,6:00,"))
        XCTAssertTrue(lines[1].contains("/km"))
    }

    func testZones_neverShowABackwardsHeartRateRange() {
        let lt1 = ThresholdPoint(intensity: 200, heartRate: 145, lactate: 1.5)
        let lt2 = ThresholdPoint(intensity: 280, heartRate: 160, lactate: 3.5)
        for system in ZoneSystem.allCases {
            for row in TrainingZoneCalculator.zoneRows(lt1: lt1, lt2: lt2, maxHR: 176, system: system) {
                if let lower = row.heartRateLower, let upper = row.heartRateUpper, upper < lower {
                    XCTAssertNil(row.heartRateText, "\(system) \(row.name)")
                }
            }
        }
    }
}
