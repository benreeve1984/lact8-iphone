import SwiftUI
import CoreData

/// The full report for one test: thresholds, what they mean, curves, zones and raw data.
/// Used both to preview a test before saving and to revisit a saved one.
struct TestReportView: View {
    let test: LactateTest
    /// True while the test has not been saved yet.
    var isPreview = false

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var newTestModel: NewTestViewModel

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \TestEntity.testDate, ascending: true)])
    private var entities: FetchedResults<TestEntity>

    @State private var showComparison = true
    @State private var showDeleteConfirmation = false
    @State private var showReplaceDraftConfirmation = false
    @State private var errorMessage: String?

    /// The saved copy when there is one, so edits made elsewhere show up here.
    private var current: LactateTest {
        guard !isPreview else { return test }
        return entities.first { $0.testId == test.id }?.decodedTest ?? test
    }

    var body: some View {
        let test = current
        let analysis = TestAnalysis(test: test)
        let allTests = entities.compactMap(\.decodedTest)
        let previous = TestStore.previousTest(before: test, among: allTests)
        let comparison = TestComparison(current: test, previous: previous)
        let hasCautions = analysis.qualityNotes.contains { $0.tone == .caution }

        ScrollView {
            VStack(spacing: 16) {
                header(test)
                thresholds(test, comparison: comparison)

                // Doubts about the data come before advice built on it.
                if hasCautions {
                    insightCard(title: "How far to trust this", subtitle: "Checks on the data you entered", insights: analysis.qualityNotes)
                }

                if !analysis.takeaways.isEmpty {
                    insightCard(title: "What this means", subtitle: "How to use these numbers in training", insights: analysis.takeaways)
                }

                curveCard(.lactate, test: test, analysis: analysis, previous: previous)
                curveCard(.heartRate, test: test, analysis: analysis, previous: previous)

                ZonesCard(analysis: analysis)

                if !hasCautions, !analysis.qualityNotes.isEmpty {
                    insightCard(title: "How far to trust this", subtitle: "Checks on the data you entered", insights: analysis.qualityNotes)
                }

                StepDataTable(points: analysis.points, unit: test.unit, lt1: test.lt1, lt2: test.lt2)

                if !test.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        CardHeader(title: "Notes")
                        Text(test.notes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .card()
                }

                methodFootnote
            }
            .padding(16)
            .readableWidth()
        }
        .background(Theme.pageBackground.ignoresSafeArea())
        .navigationTitle(isPreview ? "Results" : test.testDate.formatted(date: .abbreviated, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isPreview {
                ToolbarItem(placement: .navigationBarTrailing) {
                    actionsMenu(test)
                }
            }
        }
        .confirmationDialog("Delete this test?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete Test", role: .destructive) { delete(test) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This permanently removes the test and cannot be undone.")
        }
        .confirmationDialog("Replace the test in progress?", isPresented: $showReplaceDraftConfirmation, titleVisibility: .visible) {
            Button("Replace and Edit", role: .destructive) { beginEditing(test) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The New Test tab has unsaved values. Editing this test will discard them.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Sections

    private func header(_ test: LactateTest) -> some View {
        HStack(spacing: 12) {
            Image(systemName: test.testType.icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(test.sportName)
                    .font(.headline)
                Text(test.testDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(test.points.count) steps")
                    .font(.subheadline.weight(.semibold))
                if let minutes = test.stageMinutes {
                    Text("\(minutes) min each")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func thresholds(_ test: LactateTest, comparison: TestComparison?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(
                title: "Thresholds",
                subtitle: comparison.map {
                    let date = $0.previous.testDate.formatted(date: .abbreviated, time: .omitted)
                    return $0.days == 0 ? "Change since \(date)" : "Change since \(date), \(Self.spanText(days: $0.days)) earlier"
                }
            )
            ThresholdPair(test: test, comparison: comparison)
        }
        .card()
    }

    private func insightCard(title: String, subtitle: String, insights: [Insight]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: title, subtitle: subtitle)
            ForEach(insights) { insight in
                InsightRow(insight: insight)
            }
        }
        .card()
    }

    private func curveCard(_ metric: ResponseChart.Metric, test: LactateTest, analysis: TestAnalysis, previous: LactateTest?) -> some View {
        let comparisonPoints = showComparison ? (previous?.points ?? []) : []

        return VStack(alignment: .leading, spacing: 12) {
            ResponseChart(
                metric: metric,
                points: analysis.points,
                unit: test.unit,
                lt1: test.lt1,
                lt2: test.lt2,
                comparison: comparisonPoints,
                comparisonLabel: previous.map { $0.testDate.formatted(date: .abbreviated, time: .omitted) }
            )

            if metric == .lactate, previous != nil {
                Toggle("Overlay previous test", isOn: $showComparison.animation())
                    .font(.subheadline)
                    .tint(.accentColor)
            }
        }
        .card()
    }

    private var methodFootnote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LT1 is the last step before lactate first rises by more than 0.3 mmol/L from one step to the next (or, with no such rise, where it crosses 2.0 mmol/L). LT2 is a modified D-max estimate: the measured step furthest below the straight line from LT1 to your final step. Methodology follows Alan Couzens, \"The Science of Maximal Athletic Development\".")
            Link("Read Alan Couzens on Substack", destination: URL(string: "https://alancouzens.substack.com/")!)
                .font(.footnote.weight(.semibold))
            Text("For information only, not medical advice.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    // MARK: - Actions

    private func actionsMenu(_ test: LactateTest) -> some View {
        Menu {
            Section {
                ShareLink(item: DataExportManager.summary(of: test)) {
                    Label("Share Summary", systemImage: "text.bubble")
                }
                ShareLink(item: DataExportManager.markdown(for: test)) {
                    Label("Share Full Report", systemImage: "doc.richtext")
                }
                Button {
                    UIPasteboard.general.string = DataExportManager.markdown(for: test)
                    HapticManager.success()
                    router.showToast("Report copied as Markdown")
                } label: {
                    Label("Copy as Markdown", systemImage: "doc.on.doc")
                }
            }

            Section {
                Button {
                    if newTestModel.currentTest.hasContent, newTestModel.currentTest.id != test.id {
                        showReplaceDraftConfirmation = true
                    } else {
                        beginEditing(test)
                    }
                } label: {
                    Label("Edit Test", systemImage: "pencil")
                }

                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label("Delete Test", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Test actions")
    }

    private func beginEditing(_ test: LactateTest) {
        newTestModel.load(test)
        router.tab = .newTest
    }

    private func delete(_ test: LactateTest) {
        do {
            if let entity = try TestStore.existingEntity(for: test.id, in: viewContext) {
                try TestStore.delete(entity, in: viewContext)
            }
            newTestModel.discardEditing(ofDeleted: [test.id])
            HapticManager.warning()
            router.showToast("Test deleted")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    static func spanText(days: Int) -> String {
        switch days {
        case 0: return "today"
        case 1: return "1 day"
        case 2..<14: return "\(days) days"
        case 14..<70: return "\(days / 7) weeks"
        default: return "\(Int((Double(days) / 30.4).rounded())) months"
        }
    }
}
