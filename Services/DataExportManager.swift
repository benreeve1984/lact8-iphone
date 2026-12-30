import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// Turns tests into text athletes can share with a coach or load into a spreadsheet.
enum DataExportManager {

    enum ExportFormat: String {
        case json
        case csv
        case markdown

        var fileExtension: String {
            switch self {
            case .json: return "json"
            case .csv: return "csv"
            case .markdown: return "md"
            }
        }
    }

    // MARK: - Single test

    /// Short plain-text summary for messages.
    static func summary(of test: LactateTest) -> String {
        let unit = test.unit
        var lines = [
            "Lactate threshold test (\(test.sportName))",
            test.testDate.formatted(date: .abbreviated, time: .omitted),
            ""
        ]
        lines.append(thresholdLine("LT1", point: test.lt1, unit: unit))
        lines.append(thresholdLine("LT2", point: test.lt2, unit: unit))
        return lines.joined(separator: "\n")
    }

    /// Zones as plain text, ready to paste into a training plan.
    static func zonesText(for test: LactateTest, system: ZoneSystem) -> String {
        let analysis = TestAnalysis(test: test)
        let unit = test.unit
        var lines = [
            "Training zones, \(system.rawValue)",
            "\(test.sportName), tested \(test.testDate.formatted(date: .abbreviated, time: .omitted))",
            ""
        ]
        for row in analysis.zoneRows(system: system) {
            let range = row.isOpenEnded
                ? unit.formatOpenRange(lower: row.intensityLower)
                : unit.formatRange(lower: row.intensityLower, upper: row.intensityUpper)
            var line = "\(row.name): \(range)"
            if !unit.symbol.isEmpty { line += " \(unit.symbol)" }
            if let heartRate = row.heartRateText { line += " | \(heartRate) bpm" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static func markdown(for test: LactateTest) -> String {
        let unit = test.unit
        let analysis = TestAnalysis(test: test)
        var md = "# Lactate Threshold Test\n\n"
        md += "**Date:** \(test.testDate.formatted(date: .abbreviated, time: .omitted))  \n"
        md += "**Sport:** \(test.sportName)  \n"
        md += "**Intensity unit:** \(unit.title)\n\n"

        md += "## Thresholds\n\n"
        md += "| | \(unit.columnTitle) | Heart rate | Lactate |\n"
        md += "|---|---|---|---|\n"
        md += thresholdRow("LT1 (aerobic)", point: test.lt1, unit: unit)
        md += thresholdRow("LT2 (anaerobic)", point: test.lt2, unit: unit)
        if let obla = analysis.obla {
            md += thresholdRow("4 mmol/L reference", point: obla, unit: unit)
        }

        md += "\n## Steps\n\n"
        md += "| Step | \(unit.columnTitle)\(unit.symbol.isEmpty ? "" : " (\(unit.symbol))") | Heart rate (bpm) | Lactate (mmol/L) |\n"
        md += "|---|---|---|---|\n"
        for point in test.points {
            md += "| \(point.stepNumber) | \(unit.format(point.intensity)) | \(point.heartRate) | \(String(format: "%.1f", point.lactate)) |\n"
        }

        let notes = test.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty {
            md += "\n## Notes\n\n\(notes)\n"
        }
        return md
    }

    // MARK: - Many tests

    /// One row per step, with the test's metadata and thresholds repeated on each row.
    static func csv(for tests: [LactateTest]) -> String {
        let header = [
            "test_id", "date", "sport", "unit", "step", "intensity", "intensity_unit", "intensity_display",
            "heart_rate_bpm", "lactate_mmol", "lt1_intensity", "lt1_heart_rate", "lt1_lactate",
            "lt2_intensity", "lt2_heart_rate", "lt2_lactate", "lt1_display", "lt2_display", "notes"
        ]
        var rows = [header.joined(separator: ",")]

        // The calendar day the athlete tested on, in their own time zone.
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"

        for test in tests.sorted(by: { $0.testDate < $1.testDate }) {
            let unit = test.unit
            for point in test.points {
                let fields: [String] = [
                    test.id.uuidString,
                    dateFormatter.string(from: test.testDate),
                    test.sportName,
                    unit.rawValue,
                    String(point.stepNumber),
                    number(point.intensity),
                    // Pace is stored as speed, so say what the raw number is.
                    unit.dimension == .speed ? "km/h" : unit.symbol,
                    unit.format(point.intensity),
                    String(point.heartRate),
                    number(point.lactate),
                    test.lt1Intensity.map(number) ?? "",
                    test.lt1HeartRate.map(String.init) ?? "",
                    test.lt1Lactate.map(number) ?? "",
                    test.lt2Intensity.map(number) ?? "",
                    test.lt2HeartRate.map(String.init) ?? "",
                    test.lt2Lactate.map(number) ?? "",
                    test.lt1Intensity.map(unit.formatWithUnit) ?? "",
                    test.lt2Intensity.map(unit.formatWithUnit) ?? "",
                    test.notes
                ]
                rows.append(fields.map(escapeCSV).joined(separator: ","))
            }
        }
        return rows.joined(separator: "\n") + "\n"
    }

    static func json(for tests: [LactateTest]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(tests.sorted(by: { $0.testDate < $1.testDate })),
              let string = String(data: data, encoding: .utf8) else { return "[]" }
        return string
    }

    /// Writes an export to a temporary file so it can be shared as a document.
    static func writeTemporaryFile(named name: String, format: ExportFormat, contents: String) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(name)
            .appendingPathExtension(format.fileExtension)
        do {
            try contents.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Helpers

    /// Quotes a field when needed and neutralises spreadsheet formula injection.
    static func escapeCSV(_ field: String) -> String {
        var value = field
        if let first = value.first, "=+-@\t\r".contains(first), Double(value.replacingOccurrences(of: ",", with: ".")) == nil {
            value = "'" + value
        }
        guard value.contains(where: { ",\"\n\r".contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func number(_ value: Double) -> String {
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    private static func thresholdLine(_ name: String, point: ThresholdPoint?, unit: IntensityUnit) -> String {
        guard let point else { return "\(name): not identified" }
        return "\(name): \(unit.formatWithUnit(point.intensity)) @ \(point.heartRate) bpm (\(String(format: "%.1f", point.lactate)) mmol/L)"
    }

    private static func thresholdRow(_ name: String, point: ThresholdPoint?, unit: IntensityUnit) -> String {
        guard let point else { return "| \(name) | not identified | | |\n" }
        return "| \(name) | \(unit.formatWithUnit(point.intensity)) | \(point.heartRate) bpm | \(String(format: "%.1f", point.lactate)) mmol/L |\n"
    }
}

/// All tests as a CSV document, written only when the athlete actually shares it.
struct CSVExport: Transferable {
    let tests: [LactateTest]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            guard let url = DataExportManager.writeTemporaryFile(
                named: "lact8-tests", format: .csv, contents: DataExportManager.csv(for: export.tests)
            ) else {
                throw Lact8Error.exportFailed(format: "CSV", reason: "The file could not be written.")
            }
            return SentTransferredFile(url)
        }
    }
}

/// All tests as a JSON document.
struct JSONExport: Transferable {
    let tests: [LactateTest]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { export in
            guard let url = DataExportManager.writeTemporaryFile(
                named: "lact8-tests", format: .json, contents: DataExportManager.json(for: export.tests)
            ) else {
                throw Lact8Error.exportFailed(format: "JSON", reason: "The file could not be written.")
            }
            return SentTransferredFile(url)
        }
    }
}
