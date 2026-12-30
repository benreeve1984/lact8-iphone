import XCTest
@testable import Lact8

final class ModelAndExportTests: XCTestCase {

    // MARK: - Parsing

    func testNumberParser_acceptsDecimalComma() {
        XCTAssertEqual(NumberParser.decimal("2,5"), 2.5)
        XCTAssertEqual(NumberParser.decimal(" 1.8 "), 1.8)
        XCTAssertNil(NumberParser.decimal(""))
        XCTAssertNil(NumberParser.decimal("abc"))
        XCTAssertNil(NumberParser.decimal("inf"))
        XCTAssertNil(NumberParser.decimal("nan"))
    }

    func testNumberParser_readsPaceAsSpeed() {
        XCTAssertEqual(NumberParser.intensity("5:00") ?? 0, 12.0, accuracy: 0.0001)
        XCTAssertEqual(NumberParser.intensity("4:30") ?? 0, 13.3333, accuracy: 0.001)
        XCTAssertEqual(NumberParser.intensity("250"), 250)
        XCTAssertNil(NumberParser.intensity("4:75"), "Seconds must be below 60")
        XCTAssertNil(NumberParser.intensity("4:"))
        XCTAssertNil(NumberParser.intensity("0:00"))
        XCTAssertNil(NumberParser.intensity("-5"))
        XCTAssertNil(NumberParser.intensity("0"))
    }

    func testPaceFormatting_roundTrips() {
        XCTAssertEqual(IntensityUnit.pace.format(12.0), "5:00")
        XCTAssertEqual(IntensityUnit.pace.format(3600.0 / 277.0), "4:37")
        // 59.6 seconds must roll over to the next minute, not print ":60"
        XCTAssertEqual(IntensityUnit.pace.format(3600.0 / 299.6), "5:00")
        XCTAssertEqual(IntensityUnit.pace.formatWithUnit(15), "4:00 /km")
        XCTAssertEqual(IntensityUnit.watts.formatWithUnit(249.6), "250 W")
        XCTAssertEqual(IntensityUnit.kmh.formatWithUnit(14.25), "14.2 km/h")
    }

    func testFormatDelta() {
        XCTAssertEqual(IntensityUnit.watts.formatDelta(from: 240, to: 252), "+12 W")
        XCTAssertEqual(IntensityUnit.watts.formatDelta(from: 252, to: 240), "−12 W")
        XCTAssertEqual(IntensityUnit.watts.formatDelta(from: 240, to: 240.2), "no change")
        // 5:00/km -> 4:48/km
        XCTAssertEqual(IntensityUnit.pace.formatDelta(from: 12, to: 12.5), "12 s/km faster")
        XCTAssertEqual(IntensityUnit.pace.formatDelta(from: 12.5, to: 12), "12 s/km slower")
    }

    func testFormatRange() {
        XCTAssertEqual(IntensityUnit.watts.formatRange(lower: 0, upper: 180), "below 180")
        XCTAssertEqual(IntensityUnit.watts.formatRange(lower: 180, upper: 240), "180–240")
        XCTAssertEqual(IntensityUnit.pace.formatRange(lower: 0, upper: 12), "slower than 5:00")
        XCTAssertEqual(IntensityUnit.pace.formatRange(lower: 12, upper: 15), "5:00–4:00")
    }

    func testStep_validityRules() {
        XCTAssertTrue(TestStep(stepNumber: 1, intensity: "200", heartRate: "150", lactate: "1,8").isValid)
        XCTAssertFalse(TestStep(stepNumber: 1, intensity: "200", heartRate: "0", lactate: "1.8").isValid)
        XCTAssertFalse(TestStep(stepNumber: 1, intensity: "200", heartRate: "150", lactate: "-1").isValid)
        XCTAssertFalse(TestStep(stepNumber: 1, intensity: "200", heartRate: "", lactate: "1.8").isValid)
        XCTAssertTrue(TestStep(stepNumber: 1).isEmpty)
    }

    // MARK: - Backwards compatibility

    func testLactateTest_decodesVersionOnePayload() throws {
        // Shape written by 1.0: no intensityUnit, stageMinutes or bodyWeightKg keys.
        let json = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","testDate":757382400,"testType":"Running",
         "steps":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964F0","stepNumber":1,"intensity":"10","heartRate":"130","lactate":"1.2"}],
         "lt1Intensity":12,"lt1HeartRate":145,"lt1Lactate":1.4,"notes":"","customSportName":""}
        """
        let test = try JSONDecoder().decode(LactateTest.self, from: Data(json.utf8))

        XCTAssertEqual(test.testType, .running)
        XCTAssertNil(test.intensityUnit)
        XCTAssertEqual(test.unit, .kmh, "Legacy running tests fall back to km/h")
        XCTAssertEqual(test.lt1?.intensity, 12)
        XCTAssertNil(test.lt2)
        XCTAssertEqual(test.steps.count, 1)
    }

    func testLactateTest_roundTripsNewFields() throws {
        var test = LactateTest(testDate: Date(timeIntervalSince1970: 1_700_000_000), testType: .other)
        test.intensityUnit = .pace
        test.customSportName = "Rowing"
        test.bodyWeightKg = 72.5
        test.stageMinutes = 4

        let decoded = try JSONDecoder().decode(LactateTest.self, from: JSONEncoder().encode(test))

        XCTAssertEqual(decoded, test)
        XCTAssertEqual(decoded.sportName, "Rowing")
    }

    // MARK: - Sample data and analysis

    func testSampleData_producesExpectedThresholds() {
        let tests = SampleData.makeTests(now: Date(timeIntervalSince1970: 1_800_000_000))
        let cycling = tests.filter { $0.testType == .cycling }.sorted { $0.testDate < $1.testDate }
        let running = tests.filter { $0.testType == .running }.sorted { $0.testDate < $1.testDate }

        XCTAssertEqual(cycling.map { $0.lt1Intensity }, [180, 190, 200, 210])
        XCTAssertEqual(cycling.map { $0.lt2Intensity }, [240, 250, 260, 270])

        XCTAssertEqual(running.count, 2)
        XCTAssertEqual(running[0].unit.format(running[0].lt1Intensity ?? 0), "5:27")
        XCTAssertEqual(running[1].unit.format(running[1].lt1Intensity ?? 0), "5:00")
        XCTAssertEqual(running[0].unit.format(running[0].lt2Intensity ?? 0), "4:37")
        XCTAssertEqual(running[1].unit.format(running[1].lt2Intensity ?? 0), "4:17")
    }

    func testAnalysis_flagsLowPeakAndFewSteps() {
        var test = LactateTest(testDate: Date(), testType: .cycling)
        test.steps = [
            TestStep(stepNumber: 1, intensity: "100", heartRate: "120", lactate: "1.0"),
            TestStep(stepNumber: 2, intensity: "150", heartRate: "140", lactate: "1.2"),
            TestStep(stepNumber: 3, intensity: "200", heartRate: "160", lactate: "2.7")
        ]
        test.recalculateThresholds()

        let analysis = TestAnalysis(test: test)
        let ids = analysis.qualityNotes.map(\.id)

        XCTAssertTrue(ids.contains("few-steps"))
        XCTAssertTrue(ids.contains("low-peak"))
        XCTAssertEqual(analysis.lt1Method, .firstRise)
        XCTAssertNil(test.lt2, "Only one step above LT1, so D-max has nothing to measure")
        XCTAssertTrue(analysis.takeaways.contains { $0.id == "no-lt2" })
        XCTAssertTrue(analysis.zoneRows(system: .couzens).isEmpty)
    }

    func testAnalysis_cleanTestHasNoCautions() {
        let test = SampleData.makeTests().filter { $0.testType == .cycling }.max { $0.testDate < $1.testDate }!
        let analysis = TestAnalysis(test: test)

        XCTAssertTrue(analysis.qualityNotes.filter { $0.tone == .caution }.isEmpty,
                      "Unexpected cautions: \(analysis.qualityNotes.map(\.id))")
        XCTAssertEqual(analysis.obla?.intensity ?? 0, 300, accuracy: 0.001)
        XCTAssertEqual(analysis.zoneRows(system: .threeZone).count, 3)
        XCTAssertEqual(analysis.zoneRows(system: .touretski).count, 7)
        XCTAssertEqual(analysis.zoneRows(system: .couzens).count, 8)
        // Peak HR 173 is well above the LT2 heart rate of 150, so it is used as measured max.
        XCTAssertEqual(analysis.zoneMaxHeartRate, 173)
        XCTAssertTrue(analysis.zoneMaxHeartRateIsMeasured)
    }

    func testComparison_onlyBetweenMatchingDimensions() {
        let tests = SampleData.makeTests()
        let cycling = tests.filter { $0.testType == .cycling }.sorted { $0.testDate < $1.testDate }
        let running = tests.filter { $0.testType == .running }.sorted { $0.testDate < $1.testDate }

        let previous = TestStore.previousTest(before: cycling[3], among: tests)
        XCTAssertEqual(previous?.id, cycling[2].id)
        XCTAssertNil(TestStore.previousTest(before: cycling[0], among: tests))

        let comparison = TestComparison(current: cycling[3], previous: previous)
        XCTAssertEqual(comparison?.lt1Change, "+10 W")
        XCTAssertEqual(comparison?.lt2Improved, true)

        XCTAssertNil(TestComparison(current: cycling[3], previous: running[0]),
                     "Watts and pace are not comparable")
    }

    // MARK: - Export

    func testCSV_escapesAndHasOneRowPerStep() {
        var test = SampleData.makeTests()[0]
        test.notes = "Felt \"flat\", hot\n=SUM(A1)"
        let csv = DataExportManager.csv(for: [test])
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: true)

        XCTAssertTrue(lines[0].hasPrefix("test_id,date,sport,unit,step,intensity"))
        XCTAssertTrue(csv.contains("\"Felt \"\"flat\"\", hot"))
        XCTAssertEqual(DataExportManager.escapeCSV("=SUM(A1)"), "'=SUM(A1)")
        XCTAssertEqual(DataExportManager.escapeCSV("-1.5"), "-1.5")
        XCTAssertEqual(DataExportManager.escapeCSV("plain"), "plain")
        XCTAssertEqual(csv.components(separatedBy: test.id.uuidString).count - 1, 7, "One row per step")
    }

    func testMarkdownAndZonesText_useTheTestUnit() {
        let running = SampleData.makeTests().filter { $0.testType == .running }.max { $0.testDate < $1.testDate }!

        let markdown = DataExportManager.markdown(for: running)
        XCTAssertTrue(markdown.contains("5:00 /km"))
        XCTAssertFalse(markdown.contains(" W |"))

        let zones = DataExportManager.zonesText(for: running, system: .threeZone)
        XCTAssertTrue(zones.contains("Zone 1 - Easy: slower than 5:00 /km"))
        XCTAssertTrue(zones.contains("bpm"))
    }

    // MARK: - Draft and form

    func testViewModel_draftSurvivesRelaunchAndClearsOnReset() {
        let suite = "lact8.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = NewTestViewModel(defaults: defaults)
        model.currentTest.steps[0].intensity = "150"
        model.currentTest.steps[1].intensity = "180"

        let relaunched = NewTestViewModel(defaults: defaults)
        XCTAssertEqual(relaunched.currentTest.id, model.currentTest.id)
        XCTAssertEqual(relaunched.currentTest.steps[1].intensity, "180")

        relaunched.reset()
        XCTAssertNil(DraftStore.load(from: defaults))
        XCTAssertFalse(NewTestViewModel(defaults: defaults).currentTest.hasContent)
    }

    func testViewModel_suggestsNextIntensityAndDropsBlankRows() {
        let suite = "lact8.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = NewTestViewModel(defaults: defaults)
        let values = [("150", "120", "1.0"), ("180", "135", "1.1"), ("210", "150", "1.9"),
                      ("240", "163", "3.4"), ("270", "174", "6.2")]
        for (index, value) in values.enumerated() {
            model.currentTest.steps[index].intensity = value.0
            model.currentTest.steps[index].heartRate = value.1
            model.currentTest.steps[index].lactate = value.2
        }

        XCTAssertEqual(model.suggestedNextIntensity, "300")
        let added = model.addStep()
        XCTAssertEqual(added.intensity, "300")
        model.currentTest.steps[5].intensity = ""

        let analyzed = model.analyzedTest()
        XCTAssertEqual(analyzed.steps.count, 5, "The blank sixth row is dropped")
        XCTAssertEqual(analyzed.lt1Intensity, 180)
        XCTAssertEqual(analyzed.lt2Intensity, 240)
        XCTAssertTrue(model.canAnalyze)
    }

    func testTestStore_saveIsAnUpsert() throws {
        let context = PersistenceController(inMemory: true).container.viewContext
        var test = SampleData.makeTests()[0]

        try TestStore.save(test, in: context)
        test.notes = "edited"
        try TestStore.save(test, in: context)

        let stored = try context.fetch(TestEntity.fetchRequest())
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.decodedTest?.notes, "edited")

        try TestStore.deleteAll(in: context)
        XCTAssertEqual(try context.count(for: TestEntity.fetchRequest()), 0)
    }
}
