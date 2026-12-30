import SwiftUI

/// One threshold: its intensity, heart rate and lactate, plus the change since the last test.
struct ThresholdCard: View {
    let title: String
    let subtitle: String
    let point: ThresholdPoint?
    let unit: IntensityUnit
    let color: Color
    var change: String? = nil
    var improved: Bool? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(title)
                    .font(.subheadline.weight(.bold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let point {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(unit.format(point.intensity))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(color)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(unit.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Label("\(point.heartRate) bpm", systemImage: "heart.fill")
                    Label(String(format: "%.1f mmol/L", point.lactate), systemImage: "drop.fill")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .labelStyle(CompactLabelStyle())

                if let change {
                    HStack(spacing: 4) {
                        if let improved {
                            Image(systemName: improved ? "arrow.up.right" : "arrow.down.right")
                        }
                        Text(change)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(changeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(changeColor.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Change since last test: \(change)")
                }
            } else {
                Text("Not found")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("See the notes below.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(color.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var changeColor: Color {
        switch improved {
        case .some(true): return Theme.lt1
        case .some(false): return Theme.heart
        case .none: return .secondary
        }
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
                .font(.caption2)
                .frame(width: 14)
            configuration.title
        }
    }
}

/// LT1 and LT2 side by side.
struct ThresholdPair: View {
    let test: LactateTest
    var comparison: TestComparison? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ThresholdCard(
                title: "LT1",
                subtitle: "Aerobic",
                point: test.lt1,
                unit: test.unit,
                color: Theme.lt1,
                change: comparison?.lt1Change,
                improved: comparison?.lt1Improved
            )
            ThresholdCard(
                title: "LT2",
                subtitle: "Anaerobic",
                point: test.lt2,
                unit: test.unit,
                color: Theme.lt2,
                change: comparison?.lt2Change,
                improved: comparison?.lt2Improved
            )
        }
    }
}

/// Training zones for a test, with a picker for the zone system.
struct ZonesCard: View {
    let analysis: TestAnalysis
    @AppStorage(AppSettings.zoneSystem) private var zoneKey = ZoneSystem.threeZone.storageKey

    private var system: ZoneSystem { ZoneSystem(storageKey: zoneKey) }

    var body: some View {
        let rows = analysis.zoneRows(system: system)
        let unit = analysis.test.unit

        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Training zones", subtitle: system.summary) {
                Menu {
                    Picker("Zone system", selection: $zoneKey) {
                        ForEach(ZoneSystem.allCases) { option in
                            Text(option.rawValue).tag(option.storageKey)
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(shortName)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel("Zone system")
            }

            if rows.isEmpty {
                Text("Zones need both LT1 and LT2. Extend the test until lactate climbs clearly, then they will appear here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        ZoneRowView(row: row, unit: unit)
                        if row.id != rows.last?.id {
                            Divider().padding(.leading, 16)
                        }
                    }
                }

                if let maxHR = analysis.zoneMaxHeartRate {
                    Text(analysis.zoneMaxHeartRateIsMeasured
                         ? "Heart-rate ceilings use \(maxHR) bpm, the highest reading in this test."
                         : "Heart-rate ceilings use an estimated max of \(maxHR) bpm (LT2 heart rate + 10%).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ShareLink(item: DataExportManager.zonesText(for: analysis.test, system: system)) {
                    Label("Share zones", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .card()
    }

    private var shortName: String {
        switch system {
        case .threeZone: return "3-Zone"
        case .touretski: return "7-Zone"
        case .couzens: return "8-Zone"
        }
    }
}

struct ZoneRowView: View {
    let row: ZoneRow
    let unit: IntensityUnit

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Theme.zoneColor(row.colorName))
                .frame(width: 5)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.subheadline.weight(.semibold))
                Text(row.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                if let intensityText {
                    Text(intensityText)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    if let heartRate = row.heartRateText {
                        Text("\(heartRate) bpm")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } else if let heartRate = row.heartRateText {
                    // Short, fast zones have no power or pace band, only a heart-rate range.
                    Text("\(heartRate) bpm")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
            .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private var intensityText: String? {
        guard let range = row.intensityText(unit: unit) else { return nil }
        return unit.symbol.isEmpty ? range : "\(range) \(unit.symbol)"
    }
}

/// The recorded steps, with the lactate change between each.
struct StepDataTable: View {
    let points: [DataPoint]
    let unit: IntensityUnit
    var lt1: ThresholdPoint? = nil
    var lt2: ThresholdPoint? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Step data", subtitle: "Sorted from easiest to hardest")

            VStack(spacing: 0) {
                HStack {
                    Text("#").frame(width: 28, alignment: .leading)
                    Text(unit.symbol.isEmpty ? unit.columnTitle : unit.symbol).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("bpm").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("mmol/L").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("Change").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)

                ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                    Divider()
                    HStack {
                        HStack(spacing: 4) {
                            Text("\(point.stepNumber)")
                            if let color = markerColor(for: point) {
                                Circle().fill(color).frame(width: 7, height: 7)
                            }
                        }
                        .frame(width: 28, alignment: .leading)
                        .foregroundStyle(.secondary)

                        Text(unit.format(point.intensity))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text("\(point.heartRate)")
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text(String(format: "%.1f", point.lactate))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text(changeText(at: index))
                            .foregroundStyle(changeColor(at: index))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .card()
    }

    private func markerColor(for point: DataPoint) -> Color? {
        if let lt1, abs(lt1.intensity - point.intensity) < 0.0001 { return Theme.lt1 }
        if let lt2, abs(lt2.intensity - point.intensity) < 0.0001 { return Theme.lt2 }
        return nil
    }

    private func change(at index: Int) -> Double? {
        guard index > 0 else { return nil }
        return ((points[index].lactate - points[index - 1].lactate) * 100).rounded() / 100
    }

    private func changeText(at index: Int) -> String {
        guard let change = change(at: index) else { return "–" }
        return String(format: "%+.1f", change)
    }

    private func changeColor(at index: Int) -> Color {
        guard let change = change(at: index) else { return .secondary }
        return change > ThresholdConstants.lactateRiseThreshold ? Theme.lt2 : .secondary
    }
}
