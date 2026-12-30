import XCTest
@testable import Lact8

/// Checks both zone systems against chapter 6 of Alan Couzens' "The Science of Maximal
/// Athletic Development", using the athlete in his figure 6.12 and table 6.4:
/// aerobic threshold 130 bpm / 260 W, anaerobic threshold 158 bpm / 340 W, max 173 bpm.
final class ChapterSixZoneTests: XCTestCase {

    private let lt1 = ThresholdPoint(intensity: 260, heartRate: 130, lactate: 1.2)
    private let lt2 = ThresholdPoint(intensity: 340, heartRate: 158, lactate: 4.1)
    private let maxHR = 173

    private func rows(_ system: ZoneSystem) -> [ZoneRow] {
        TrainingZoneCalculator.zoneRows(lt1: lt1, lt2: lt2, maxHR: maxHR, system: system)
    }

    // MARK: - Couzens' 8 zones (table 6.4)

    func testCouzens_heartRatesMatchTheChartColumnsOfTable6_4() {
        let rows = rows(.couzens)
        XCTAssertEqual(rows.count, 8)

        // Zone: (chart low HR, chart high HR) as printed in the table.
        let expected: [(Int, Int)] = [
            (0, 120),    // 0 Active Recovery: below AeT-10
            (120, 130),  // 1 Easy Aerobic
            (130, 140),  // 2 Steady Endurance
            (140, 148),  // 3 Moderate Aerobic
            (148, 158),  // 4 Threshold
            (158, 173),  // 5 Max VO2: AnT to max
            (163, 173),  // 6 Lactate Tolerance/Production: max-10 to max
            (140, 158)   // 7 Speed: AeT+10 to AnT
        ]
        for (index, range) in expected.enumerated() {
            XCTAssertEqual(rows[index].heartRateLower, range.0, rows[index].name)
            XCTAssertEqual(rows[index].heartRateUpper, range.1, rows[index].name)
        }
        XCTAssertEqual(rows[0].heartRateText, "below 120")
        XCTAssertEqual(rows[7].heartRateText, "140–158")
    }

    func testCouzens_powerBandsMatchFigure6_12ForZonesTwoToFour() {
        let rows = rows(.couzens)
        XCTAssertEqual(rows[2].intensityText(unit: .watts), "260–280")
        XCTAssertEqual(rows[3].intensityText(unit: .watts), "280–320")
        XCTAssertEqual(rows[4].intensityText(unit: .watts), "320–340")
        XCTAssertEqual(rows[1].intensityUpper, 260)
        XCTAssertEqual(rows[0].intensityText(unit: .watts), "below 240")
    }

    func testCouzens_zonesAboveThresholdHaveNoInventedPowerCeiling() {
        let rows = rows(.couzens)
        XCTAssertEqual(rows[5].intensityText(unit: .watts), "above 340")
        XCTAssertNil(rows[6].intensityText(unit: .watts), "Lactate work is set by effort")
        XCTAssertNil(rows[7].intensityText(unit: .watts), "Speed has no power band")
        XCTAssertEqual(rows[5].intensityText(unit: .pace), "faster than \(IntensityUnit.pace.format(340))")
    }

    // MARK: - Touretski's 7 zones (table 6.3 and the text beneath it)

    func testTouretski_gapBetweenThresholdsIsSplitInThree() {
        let rows = rows(.touretski)
        XCTAssertEqual(rows.map { String($0.name.prefix(2)) }, ["A1", "A2", "AT", "MV", "LT", "LP", "SP"])

        // A1 is everything below the first threshold.
        XCTAssertEqual(rows[0].intensityText(unit: .watts), "below 260")
        XCTAssertEqual(rows[0].heartRateText, "below 130")

        // A2 is the bottom third of the gap, just above the first threshold.
        XCTAssertEqual(rows[1].intensityLower, 260, accuracy: 0.001)
        XCTAssertEqual(rows[1].intensityUpper, 260 + 80.0 / 3, accuracy: 0.001)
        XCTAssertEqual(rows[1].heartRateLower, 130)
        XCTAssertEqual(rows[1].heartRateUpper, 139)

        // AT is the top third, just below the second threshold. The middle belongs to no zone.
        XCTAssertEqual(rows[2].intensityLower, 340 - 80.0 / 3, accuracy: 0.001)
        XCTAssertEqual(rows[2].intensityUpper, 340, accuracy: 0.001)
        XCTAssertEqual(rows[2].heartRateLower, 149)
        XCTAssertEqual(rows[2].heartRateUpper, 158)
        XCTAssertGreaterThan(rows[2].intensityLower, rows[1].intensityUpper)
    }

    func testTouretski_everythingElseSitsAboveTheSecondThreshold() {
        let rows = rows(.touretski)

        XCTAssertEqual(rows[3].intensityText(unit: .watts), "above 340")
        XCTAssertEqual(rows[3].heartRateText, "158–173")

        // LT and LP: 95-100% of max heart rate, no power band.
        for index in [4, 5] {
            XCTAssertNil(rows[index].intensityText(unit: .watts), rows[index].name)
            XCTAssertEqual(rows[index].heartRateText, "164–173", rows[index].name)
        }

        // Speed: 80-85% of max heart rate, no power band.
        XCTAssertNil(rows[6].intensityText(unit: .watts))
        XCTAssertEqual(rows[6].heartRateText, "138–147")
    }

    func testTouretski_descriptionsCarryTheLactateRangesFromTable6_3() {
        let rows = rows(.touretski)
        let lactate = ["1-2 mmol/L", "2-3 mmol/L", "3-5 mmol/L", "5-10 mmol/L", "8-15 mmol/L", "8-12 mmol/L", "3-6 mmol/L"]
        for (row, range) in zip(rows, lactate) {
            XCTAssertTrue(row.detail.contains(range), "\(row.name) should mention \(range)")
        }
    }

    // MARK: - Close thresholds

    func testCloseThresholds_neverProduceARangeThatRunsBackwards() {
        let near1 = ThresholdPoint(intensity: 200, heartRate: 150, lactate: 1.5)
        let near2 = ThresholdPoint(intensity: 215, heartRate: 162, lactate: 3.0)
        for system in ZoneSystem.allCases {
            for row in TrainingZoneCalculator.zoneRows(lt1: near1, lt2: near2, maxHR: 180, system: system) {
                if row.span == .closed {
                    XCTAssertGreaterThanOrEqual(row.intensityUpper, row.intensityLower, "\(system) \(row.name)")
                }
                if let lower = row.heartRateLower, let upper = row.heartRateUpper, upper < lower {
                    XCTAssertNil(row.heartRateText, "\(system) \(row.name)")
                }
            }
        }
        // Zone 3 has no heart-rate room when the thresholds are under 20 bpm apart.
        let couzens = TrainingZoneCalculator.zoneRows(lt1: near1, lt2: near2, maxHR: 180, system: .couzens)
        XCTAssertNil(couzens[3].heartRateText)
    }

    func testZonesExport_leavesOutBandsThatDoNotExist() {
        let test = SampleData.makeTests()[3]
        let text = DataExportManager.zonesText(for: test, system: .couzens)
        let speed = text.split(separator: "\n").first { $0.contains("Zone 7") }.map(String.init) ?? ""
        XCTAssertTrue(speed.contains("bpm"))
        XCTAssertFalse(speed.contains(" W"), speed)
    }
}
