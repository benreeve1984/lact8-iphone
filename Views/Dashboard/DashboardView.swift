import SwiftUI
import Charts
import CoreData

/// Home screen: where the athlete's thresholds stand today and how they have moved.
struct DashboardView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var newTestModel: NewTestViewModel

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \TestEntity.testDate, ascending: true)],
        animation: .default)
    private var entities: FetchedResults<TestEntity>

    @State private var selectedSport: String?
    @State private var metric: TrendMetric = .intensity
    @State private var errorMessage: String?

    enum TrendMetric: Hashable {
        case intensity, heartRate
    }

    var body: some View {
        let tests = entities.compactMap(\.decodedTest)
        let sports = Self.sports(in: tests)
        let sport = selectedSport.flatMap { sports.contains($0) ? $0 : nil } ?? sports.first
        let series = Self.series(for: sport, in: tests)

        NavigationStack {
            Group {
                if let latest = series.last {
                    content(latest: latest, series: series, sports: sports, sport: sport)
                } else {
                    ScrollView {
                        EmptyStateView(
                            icon: "waveform.path.ecg",
                            title: "Find your thresholds",
                            message: "Record a step test to see your LT1 and LT2, personal training zones, and how they change over time."
                        ) {
                            Button {
                                router.tab = .newTest
                            } label: {
                                Text("Start a Test")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Explore with Sample Data") {
                                loadSampleData()
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                        .padding(.top, 40)
                    }
                }
            }
            .background(Theme.pageBackground.ignoresSafeArea())
            .navigationTitle("Overview")
            .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: - Content

    private func content(latest: LactateTest, series: [LactateTest], sports: [String], sport: String?) -> some View {
        let analysis = TestAnalysis(test: latest)
        let previous = TestStore.previousTest(before: latest, among: series)
        let cautions = analysis.qualityNotes.filter { $0.tone == .caution }
        let comparison = TestComparison(current: latest, previous: previous)
        let daysSince = max(0, Calendar.current.dateComponents([.day], from: latest.testDate, to: Date()).day ?? 0)

        return ScrollView {
            VStack(spacing: 16) {
                if sports.count > 1 {
                    Picker("Sport", selection: Binding(
                        get: { sport ?? "" },
                        set: { selectedSport = $0 }
                    )) {
                        ForEach(sports, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if SampleData.isSample(latest) {
                    VStack(alignment: .leading, spacing: 10) {
                        InsightRow(insight: Insight(
                            id: "sample",
                            icon: "wand.and.stars",
                            title: "This is sample data",
                            detail: "These numbers are examples, not yours. Remove them once you have had a look around.",
                            tone: .caution
                        ))
                        Button("Remove Sample Tests") { removeSampleData() }
                            .font(.subheadline.weight(.semibold))
                    }
                    .card()
                }

                currentCard(latest: latest, comparison: comparison, daysSince: daysSince)

                if !cautions.isEmpty {
                    InsightRow(insight: Insight(
                        id: "quality",
                        icon: "exclamationmark.triangle.fill",
                        title: cautions.count == 1 ? cautions[0].title : "\(cautions.count) things to check on this test",
                        detail: "Open the test in History to see how far to trust these numbers before training by them.",
                        tone: .caution
                    ))
                    .card()
                }

                if daysSince >= 56 {
                    InsightRow(insight: Insight(
                        id: "retest",
                        icon: "calendar.badge.clock",
                        title: "Time for a retest?",
                        detail: "It has been \(TestReportView.spanText(days: daysSince)) since this test. Thresholds move with training, so many athletes retest every 6 to 8 weeks to keep their zones current.",
                        tone: .caution
                    ))
                    .card()
                }

                trendCard(series: series, unit: latest.unit)

                ZonesCard(analysis: analysis)

                if !analysis.takeaways.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        CardHeader(title: "From your latest test")
                        ForEach(analysis.takeaways.prefix(3)) { insight in
                            InsightRow(insight: insight)
                        }
                    }
                    .card()
                }
            }
            .padding(16)
            .readableWidth()
        }
    }

    private func currentCard(latest: LactateTest, comparison: TestComparison?, daysSince: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(
                title: "Current thresholds",
                subtitle: "\(latest.sportName) · tested \(daysSince == 0 ? "today" : "\(TestReportView.spanText(days: daysSince)) ago")"
            ) {
                Image(systemName: latest.testType.icon)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }

            ThresholdPair(test: latest, comparison: comparison)

            if comparison != nil {
                Text("Change is measured against your previous \(latest.sportName.lowercased()) test.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            NavigationLink {
                TestReportView(test: latest)
            } label: {
                HStack {
                    Text("Open full report")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                }
                .padding(.top, 2)
            }
        }
        .card()
    }

    private func trendCard(series: [LactateTest], unit: IntensityUnit) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Progression", subtitle: trendSummary(series: series, unit: unit))

            if series.count < 2 {
                HStack(spacing: 12) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("Save a second test in this sport to chart how your thresholds are moving.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } else {
                Picker("Metric", selection: $metric) {
                    Text(unit.columnTitle).tag(TrendMetric.intensity)
                    Text("Heart rate").tag(TrendMetric.heartRate)
                }
                .pickerStyle(.segmented)

                Chart {
                    ForEach(series) { test in
                        if let value = value(of: test, threshold: 1) {
                            LineMark(
                                x: .value("Date", test.testDate),
                                y: .value("Value", value),
                                series: .value("Threshold", "LT1")
                            )
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            .foregroundStyle(Theme.lt1)

                            PointMark(x: .value("Date", test.testDate), y: .value("Value", value))
                                .symbolSize(60)
                                .foregroundStyle(Theme.lt1)
                        }
                        if let value = value(of: test, threshold: 2) {
                            LineMark(
                                x: .value("Date", test.testDate),
                                y: .value("Value", value),
                                series: .value("Threshold", "LT2")
                            )
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            .foregroundStyle(Theme.lt2)

                            PointMark(x: .value("Date", test.testDate), y: .value("Value", value))
                                .symbolSize(60)
                                .foregroundStyle(Theme.lt2)
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks { axisValue in
                        AxisGridLine()
                        AxisValueLabel {
                            if let number = axisValue.as(Double.self) {
                                Text(metric == .intensity ? unit.format(number) : String(format: "%.0f", number))
                            }
                        }
                    }
                }
                .chartYAxisLabel(metric == .intensity ? (unit.symbol.isEmpty ? unit.columnTitle : unit.symbol) : "bpm")
                .chartLegend(.hidden)
                .frame(height: 220)
                .accessibilityLabel("Threshold progression")

                HStack(spacing: 14) {
                    legendItem("LT1", color: Theme.lt1)
                    legendItem("LT2", color: Theme.lt2)
                    Spacer()
                    Text("\(series.count) tests")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func legendItem(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }

    private func value(of test: LactateTest, threshold: Int) -> Double? {
        let point = threshold == 1 ? test.lt1 : test.lt2
        guard let point else { return nil }
        return metric == .intensity ? point.intensity : Double(point.heartRate)
    }

    private func trendSummary(series: [LactateTest], unit: IntensityUnit) -> String? {
        guard metric == .intensity, series.count >= 2,
              let first = series.first(where: { $0.lt2Intensity != nil }),
              let last = series.last,
              first.id != last.id,
              let old = first.lt2Intensity, let new = last.lt2Intensity, old > 0 else { return nil }
        let days = max(0, Calendar.current.dateComponents([.day], from: first.testDate, to: last.testDate).day ?? 0)
        let percent = (new - old) / old * 100
        let change = unit.formatDelta(from: old, to: new)
        if change == "no change" {
            return "LT2 unchanged over \(TestReportView.spanText(days: days))"
        }
        return "LT2 \(change) (\(String(format: "%+.1f", percent))%\(unit == .pace ? " speed" : "")) over \(TestReportView.spanText(days: days))"
    }

    // MARK: - Data

    /// Sport names that have at least one test, most recently tested first.
    static func sports(in tests: [LactateTest]) -> [String] {
        var seen: [String] = []
        for test in tests.sorted(by: { $0.testDate > $1.testDate }) where !seen.contains(test.sportName) {
            seen.append(test.sportName)
        }
        return seen
    }

    /// Tests for one sport that can be compared with its latest test, oldest first.
    static func series(for sport: String?, in tests: [LactateTest]) -> [LactateTest] {
        guard let sport else { return [] }
        let matching = tests.filter { $0.sportName == sport }.sorted { $0.testDate < $1.testDate }
        guard let dimension = matching.last?.unit.dimension else { return [] }
        return matching.filter { $0.unit.dimension == dimension }
    }

    private func removeSampleData() {
        do {
            try SampleData.removeAll(from: viewContext)
            newTestModel.discardEditing(ofDeleted: SampleData.ids)
            router.showToast("Sample tests removed")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadSampleData() {
        do {
            try SampleData.insert(into: viewContext)
            HapticManager.success()
            router.showToast("Sample tests added")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
