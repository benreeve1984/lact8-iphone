import SwiftUI
import CoreData

struct TestHistoryView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var newTestModel: NewTestViewModel

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \TestEntity.testDate, ascending: false)],
        animation: .default)
    private var entities: FetchedResults<TestEntity>

    @State private var pendingDelete: LactateTest?
    @State private var errorMessage: String?

    var body: some View {
        let tests = entities.compactMap(\.decodedTest)
        let groups = Self.groupByYear(tests)

        NavigationStack {
            Group {
                if tests.isEmpty {
                    ScrollView {
                        EmptyStateView(
                            icon: "clock.arrow.circlepath",
                            title: "No tests yet",
                            message: "Every test you save is kept here with its full report, ready to compare or export."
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
                        }
                        .padding(.top, 40)
                    }
                    .background(Theme.pageBackground.ignoresSafeArea())
                } else {
                    List {
                        ForEach(groups, id: \.year) { group in
                            Section(String(group.year)) {
                                ForEach(group.tests) { test in
                                    NavigationLink {
                                        TestReportView(test: test)
                                    } label: {
                                        TestHistoryRow(test: test, previous: TestStore.previousTest(before: test, among: tests))
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            pendingDelete = test
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("History")
            .toolbar {
                if !tests.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        exportMenu(tests)
                    }
                }
            }
            .confirmationDialog(
                "Delete this test?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { test in
                Button("Delete Test", role: .destructive) { delete(test) }
                Button("Cancel", role: .cancel) { }
            } message: { test in
                Text("\(test.sportName), \(test.testDate.formatted(date: .abbreviated, time: .omitted)). This cannot be undone.")
            }
            .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func exportMenu(_ tests: [LactateTest]) -> some View {
        Menu {
            Section("Export all \(tests.count) tests") {
                ShareLink(item: CSVExport(tests: tests), preview: SharePreview("Lact8 tests (CSV)")) {
                    Label("CSV (one row per step)", systemImage: "tablecells")
                }
                ShareLink(item: JSONExport(tests: tests), preview: SharePreview("Lact8 tests (JSON)")) {
                    Label("JSON (full detail)", systemImage: "curlybraces")
                }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel("Export tests")
    }

    private func delete(_ test: LactateTest) {
        do {
            if let entity = try TestStore.existingEntity(for: test.id, in: viewContext) {
                try TestStore.delete(entity, in: viewContext)
            }
            newTestModel.discardEditing(ofDeleted: [test.id])
            HapticManager.warning()
        } catch {
            errorMessage = error.localizedDescription
        }
        pendingDelete = nil
    }

    static func groupByYear(_ tests: [LactateTest]) -> [(year: Int, tests: [LactateTest])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: tests) { calendar.component(.year, from: $0.testDate) }
        return grouped
            .map { (year: $0.key, tests: $0.value.sorted { $0.testDate > $1.testDate }) }
            .sorted { $0.year > $1.year }
    }
}

struct TestHistoryRow: View {
    let test: LactateTest
    let previous: LactateTest?

    var body: some View {
        let unit = test.unit
        let comparison = TestComparison(current: test, previous: previous)

        HStack(spacing: 12) {
            Image(systemName: test.testType.icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 38, height: 38)
                .background(Color.accentColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(test.testDate.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.subheadline.weight(.semibold))
                    Text(test.sportName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        thresholdText("LT1", point: test.lt1, unit: unit, color: Theme.lt1)
                        thresholdText("LT2", point: test.lt2, unit: unit, color: Theme.lt2)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        thresholdText("LT1", point: test.lt1, unit: unit, color: Theme.lt1)
                        thresholdText("LT2", point: test.lt2, unit: unit, color: Theme.lt2)
                    }
                }

                if let change = comparison?.lt2Change, let improved = comparison?.lt2Improved {
                    Label("LT2 \(change)", systemImage: improved ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(improved ? Theme.lt1 : Theme.heart)
                        .labelStyle(CompactLabelStyle())
                }
            }

            Spacer(minLength: 8)

            Sparkline(points: test.points)
                .frame(width: 56, height: 30)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func thresholdText(_ name: String, point: ThresholdPoint?, unit: IntensityUnit, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(point.map { "\(name) \(unit.formatWithUnit($0.intensity))" } ?? "\(name) not found")
                .font(.caption)
                .foregroundStyle(point == nil ? .secondary : .primary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }
}
