import SwiftUI
import CoreData

struct SettingsView: View {
    @AppStorage(AppSettings.defaultSport) private var defaultSport = LactateTest.TestType.cycling.rawValue
    @AppStorage(AppSettings.zoneSystem) private var zoneKey = ZoneSystem.threeZone.storageKey
    @AppStorage(AppSettings.stageMinutes) private var stageMinutes = AppSettings.defaultStageMinutes
    @AppStorage(AppSettings.bodyWeightKg) private var bodyWeightKg = 0.0

    @State private var weightText = ""
    @State private var showClearDataAlert = false
    @State private var showOnboarding = false
    @State private var errorMessage: String?
    @FocusState private var weightFocused: Bool

    @Environment(\.managedObjectContext) private var viewContext
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var newTestModel: NewTestViewModel

    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \TestEntity.testDate, ascending: false)])
    private var entities: FetchedResults<TestEntity>

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Default sport", selection: $defaultSport) {
                        ForEach(LactateTest.TestType.allCases, id: \.self) { type in
                            Text(type.rawValue).tag(type.rawValue)
                        }
                    }

                    Stepper(value: $stageMinutes, in: 1...15) {
                        HStack {
                            Text("Stage length")
                            Spacer()
                            Text("\(stageMinutes) min")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Text("New tests")
                } footer: {
                    Text("Five-minute stages give lactate time to settle. The unit you last used for each sport is remembered automatically.")
                }

                Section {
                    Picker("Zone system", selection: $zoneKey) {
                        ForEach(ZoneSystem.allCases) { system in
                            Text(system.rawValue).tag(system.storageKey)
                        }
                    }

                    HStack {
                        Text("Body weight")
                        Spacer()
                        TextField("Optional", text: $weightText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($weightFocused)
                            .frame(maxWidth: 110)
                        Text("kg")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Analysis")
                } footer: {
                    Text("\(ZoneSystem(storageKey: zoneKey).summary) Body weight adds W/kg to new power-based tests.")
                }

                Section("Help") {
                    Button {
                        showOnboarding = true
                    } label: {
                        Label("Replay Introduction", systemImage: "play.circle")
                    }
                }

                Section {
                    Button {
                        loadSampleData()
                    } label: {
                        Label("Add Sample Tests", systemImage: "wand.and.stars")
                    }

                    if hasSamples {
                        Button {
                            removeSampleData()
                        } label: {
                            Label("Remove Sample Tests", systemImage: "wand.and.stars.inverse")
                        }
                    }

                    Button(role: .destructive) {
                        showClearDataAlert = true
                    } label: {
                        Label("Delete All Tests", systemImage: "trash")
                            .foregroundStyle(entities.isEmpty ? Color.secondary : Color.red)
                    }
                    .disabled(entities.isEmpty)
                } header: {
                    Text("Data")
                } footer: {
                    Text("\(entities.count) saved test\(entities.count == 1 ? "" : "s"). Tests stay on this device. Export them from the History tab.")
                }

                Section("Acknowledgements") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("The lactate testing methodology in this app is based on what I learned from Alan Couzens via the MadCrew Forum and his excellent Substack book.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Link(destination: URL(string: "https://alancouzens.substack.com/")!) {
                            Label("Alan Couzens on Substack", systemImage: "book.fill")
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("\(appVersion) (\(buildNumber))")
                            .foregroundStyle(.secondary)
                    }

                    Link(destination: URL(string: "https://github.com/benreeve1984/lact8-iphone")!) {
                        Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text("This app is for informational purposes only and does not constitute medical advice. Consult a qualified professional before making training decisions.")
                }
            }
            .navigationTitle("Settings")
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { weightFocused = false }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                weightText = bodyWeightKg > 0 ? Self.formatWeight(bodyWeightKg) : ""
            }
            .onChange(of: weightFocused) { focused in
                // Store the finished entry, never a half-typed one.
                if !focused { commitWeight() }
            }
            .onDisappear {
                if weightFocused { commitWeight() }
            }
            .alert("Delete all tests?", isPresented: $showClearDataAlert) {
                Button("Cancel", role: .cancel) { }
                Button("Delete All", role: .destructive) {
                    clearAllData()
                }
            } message: {
                Text("This permanently deletes all \(entities.count) saved tests. This cannot be undone.")
            }
            .alert("Something went wrong", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "")
            }
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingView(hasSeenOnboarding: Binding(
                    get: { !showOnboarding },
                    set: { if $0 { showOnboarding = false } }
                ))
            }
        }
    }

    private static func formatWeight(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"
    }

    private var hasSamples: Bool {
        entities.contains { $0.testId.map(SampleData.ids.contains) ?? false }
    }

    private func commitWeight() {
        let text = weightText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            bodyWeightKg = 0
        } else if let value = NumberParser.decimal(text), (20...250).contains(value) {
            bodyWeightKg = value
        } else {
            errorMessage = "Body weight must be between 20 and 250 kg. The previous value was kept."
        }
        weightText = bodyWeightKg > 0 ? Self.formatWeight(bodyWeightKg) : ""
    }

    private func removeSampleData() {
        do {
            try SampleData.removeAll(from: viewContext)
            newTestModel.discardEditing(ofDeleted: SampleData.ids)
            HapticManager.warning()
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

    private func clearAllData() {
        do {
            try TestStore.deleteAll(in: viewContext)
            newTestModel.discardEditing(ofDeleted: nil)
            HapticManager.warning()
            router.showToast("All tests deleted")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
