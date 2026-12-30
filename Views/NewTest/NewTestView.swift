import SwiftUI

struct NewTestView: View {
    @EnvironmentObject private var viewModel: NewTestViewModel
    @EnvironmentObject private var router: AppRouter
    @Environment(\.managedObjectContext) private var viewContext

    @StateObject private var timer = StageTimer()
    @AppStorage(AppSettings.stageMinutes) private var stageMinutes = AppSettings.defaultStageMinutes

    @FocusState private var focusedField: Field?
    @State private var resultsTest: LactateTest?
    @State private var showClearConfirmation = false
    @State private var saveError: String?

    struct Field: Hashable {
        let stepID: UUID
        let kind: NewTestViewModel.FieldKind
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: 16) {
                        if viewModel.isEditingSavedTest {
                            editingBanner
                        }
                        setupCard
                        timerCard
                        stepsCard
                        previewCard
                        notesCard
                    }
                    .padding(16)
                    .readableWidth()
                }
                .onChange(of: focusedField) { field in
                    // Centre the row being edited so the keyboard bar never covers it.
                    guard let field else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        scroller.scrollTo(field.stepID, anchor: .center)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.pageBackground.ignoresSafeArea())
            .navigationTitle(viewModel.isEditingSavedTest ? "Edit Test" : "New Test")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Clear") {
                        showClearConfirmation = true
                    }
                    .disabled(!viewModel.currentTest.hasContent && !viewModel.isEditingSavedTest)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Button {
                        moveFocus(by: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .disabled(!canMoveFocus(by: -1))
                    .accessibilityLabel("Previous field")

                    Button {
                        moveFocus(by: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .disabled(!canMoveFocus(by: 1))
                    .accessibilityLabel("Next field")

                    Spacer()

                    Button("Done") {
                        focusedField = nil
                    }
                    .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if focusedField == nil {
                    analyzeBar
                }
            }
            .confirmationDialog(
                viewModel.isEditingSavedTest ? "Discard your edits?" : "Clear this test?",
                isPresented: $showClearConfirmation,
                titleVisibility: .visible
            ) {
                Button(viewModel.isEditingSavedTest ? "Discard Edits" : "Clear All Values", role: .destructive) {
                    timer.reset()
                    viewModel.reset()
                    HapticManager.warning()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(viewModel.isEditingSavedTest
                     ? "The saved test stays as it was."
                     : "Every value you have entered will be removed.")
            }
            .sheet(item: $resultsTest) { test in
                resultsSheet(test)
            }
            .onAppear {
                viewModel.refreshIfUntouched()
            }
            .onChange(of: stageMinutes) { minutes in
                // A test under way keeps the stage length it started with.
                if !timer.hasStarted {
                    timer.stageLength = TimeInterval(minutes * 60)
                }
            }
            .onChange(of: viewModel.currentTest.id) { _ in
                // The timer belongs to the test that was on screen when it started.
                timer.reset()
            }
            .onChange(of: timer.stage) { stage in
                // Make sure there is a row waiting for the stage that just began. Capped so a
                // timer left running overnight cannot add hundreds of rows.
                while viewModel.currentTest.steps.count < min(stage, 20) {
                    viewModel.addStep()
                }
            }
        }
    }

    // MARK: - Cards

    private var editingBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "pencil.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Editing a saved test")
                    .font(.subheadline.weight(.semibold))
                Text("Saving replaces the test from \(viewModel.currentTest.testDate.formatted(date: .abbreviated, time: .omitted)). Tap Clear to leave it unchanged.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card(padding: 14)
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Sport", selection: Binding(
                get: { viewModel.currentTest.testType },
                set: { viewModel.setSport($0) }
            )) {
                ForEach(LactateTest.TestType.allCases, id: \.self) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .pickerStyle(.segmented)

            if viewModel.currentTest.testType == .other {
                TextField("Sport name, e.g. Rowing", text: $viewModel.currentTest.customSportName)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Theme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack {
                Label("Intensity", systemImage: "speedometer")
                    .font(.subheadline)
                Spacer()
                Picker("Intensity unit", selection: Binding(
                    get: { viewModel.unit },
                    set: { viewModel.setUnit($0) }
                )) {
                    ForEach(IntensityUnit.options(for: viewModel.currentTest.testType)) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }

            Divider()

            DatePicker(selection: $viewModel.currentTest.testDate, in: ...Date(), displayedComponents: .date) {
                Label("Test date", systemImage: "calendar")
                    .font(.subheadline)
            }

            if viewModel.unit == .pace {
                Text("Enter pace as minutes:seconds per km, e.g. 4:30.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var timerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(Color(.systemFill), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: timer.progress)
                        .stroke(timer.isInSampleWindow ? Theme.lt2 : Color.accentColor,
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: timer.progress)
                    Text("\(timer.stage)")
                        .font(.system(.title3, design: .rounded).weight(.bold))
                }
                .frame(width: 54, height: 54)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(timer.hasStarted ? "Stage \(timer.stage)" : "Stage timer")
                        .font(.subheadline.weight(.semibold))
                    Text(timer.remainingText)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(timer.isInSampleWindow ? Theme.lt2 : .primary)
                        .accessibilityLabel("Time left in stage: \(timer.remainingText)")
                }

                Spacer(minLength: 8)

                if timer.hasStarted {
                    Button {
                        timer.skipToNextStage()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Skip to next stage")
                }

                Button {
                    if timer.isRunning {
                        timer.pause()
                    } else {
                        timer.start()
                    }
                    HapticManager.impact(style: .light)
                } label: {
                    Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(timer.isRunning ? "Pause timer" : "Start timer")
            }

            if timer.isInSampleWindow {
                HStack {
                    Label("Take your lactate sample and note heart rate now.", systemImage: "drop.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.lt2)
                    Spacer(minLength: 8)
                    Button("Reset") { timer.reset() }
                        .font(.footnote.weight(.semibold))
                }
            } else if timer.hasStarted {
                HStack {
                    Text("Sample in the last 30 seconds of each stage. The screen stays on while the timer runs.")
                    Spacer(minLength: 8)
                    Button("Reset") { timer.reset() }
                        .font(.footnote.weight(.semibold))
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("Optional. Times each stage and buzzes when it is time to sample.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Stepper(value: $stageMinutes, in: 1...15) {
                        Text("\(stageMinutes) min")
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                    }
                    .fixedSize()
                    .accessibilityLabel("Stage length")
                    .accessibilityValue("\(stageMinutes) minutes")
                }
            }
        }
        .card()
    }

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("#")
                    .frame(width: 26)
                Text(viewModel.unit.symbol.isEmpty ? viewModel.unit.columnTitle : "\(viewModel.unit.columnTitle) (\(viewModel.unit.symbol))")
                    .frame(maxWidth: .infinity)
                Text("HR (bpm)")
                    .frame(maxWidth: .infinity)
                Text("Lactate")
                    .frame(maxWidth: .infinity)
                Color.clear.frame(width: 26, height: 1)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            ForEach($viewModel.currentTest.steps) { $step in
                StepEntryRow(
                    step: $step,
                    unit: viewModel.unit,
                    isCurrentStage: timer.hasStarted && timer.stage == step.stepNumber,
                    canDelete: viewModel.canDeleteSteps,
                    focusedField: $focusedField,
                    state: { viewModel.state(of: $0, in: step) },
                    onDelete: {
                        withAnimation { viewModel.deleteStep(id: step.id) }
                    }
                )
                .id(step.id)
            }

            Button {
                withAnimation {
                    let step = viewModel.addStep()
                    focusedField = Field(stepID: step.id, kind: step.intensity.isEmpty ? .intensity : .heartRate)
                }
                HapticManager.impact(style: .light)
            } label: {
                Label("Add step", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .padding(.top, 4)

            if let warning = fieldWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.lt2)
            }
        }
        .card()
    }

    @ViewBuilder
    private var previewCard: some View {
        let points = viewModel.currentTest.points
        if points.count >= 2 {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: "Live curve", subtitle: "Updates as you enter each step")
                ResponseChart(
                    metric: .lactate,
                    points: points,
                    unit: viewModel.unit,
                    height: 170,
                    showsHeader: false
                )
            }
            .card()
        }
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(title: "Notes", subtitle: "Conditions, equipment, how it felt")
            TextField("Optional", text: $viewModel.currentTest.notes, axis: .vertical)
                .lineLimit(2...6)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .card()
    }

    private var analyzeBar: some View {
        VStack(spacing: 8) {
            Button {
                focusedField = nil
                HapticManager.impact(style: .medium)
                resultsTest = viewModel.analyzedTest()
            } label: {
                Text("Analyze Test")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.canAnalyze)

            Text(viewModel.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func resultsSheet(_ test: LactateTest) -> some View {
        NavigationStack {
            TestReportView(test: test, isPreview: true)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back") { resultsTest = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(viewModel.isEditingSavedTest ? "Update" : "Save") {
                            save(test)
                        }
                        .fontWeight(.semibold)
                    }
                }
                .alert("Could not save", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                    Button("OK", role: .cancel) { }
                } message: {
                    Text(saveError ?? "")
                }
        }
        .environmentObject(viewModel)
        .environmentObject(router)
        .environment(\.managedObjectContext, viewContext)
    }

    // MARK: - Behaviour

    private var fieldWarning: String? {
        let steps = viewModel.currentTest.steps
        let kinds: [NewTestViewModel.FieldKind] = [.intensity, .heartRate, .lactate]
        let states = steps.flatMap { step in kinds.map { viewModel.state(of: $0, in: step) } }
        if states.contains(.invalid) {
            return "Fields outlined in red are not valid numbers."
        }
        if states.contains(.unlikely) {
            return "Values outlined in orange look unusual. Check them for typos."
        }
        return nil
    }

    private func save(_ test: LactateTest) {
        let wasEditing = viewModel.isEditingSavedTest
        do {
            try viewModel.save(test, context: viewContext)
            timer.reset()
            HapticManager.success()
            resultsTest = nil
            router.tab = .dashboard
            router.showToast(wasEditing ? "Test updated" : "Test saved")
        } catch {
            HapticManager.error()
            saveError = error.localizedDescription
        }
    }

    private var fieldOrder: [Field] {
        viewModel.currentTest.steps.flatMap { step in
            [Field(stepID: step.id, kind: .intensity),
             Field(stepID: step.id, kind: .heartRate),
             Field(stepID: step.id, kind: .lactate)]
        }
    }

    private func canMoveFocus(by offset: Int) -> Bool {
        guard let focusedField, let index = fieldOrder.firstIndex(of: focusedField) else { return false }
        return fieldOrder.indices.contains(index + offset)
    }

    private func moveFocus(by offset: Int) {
        guard let focusedField, let index = fieldOrder.firstIndex(of: focusedField),
              fieldOrder.indices.contains(index + offset) else { return }
        self.focusedField = fieldOrder[index + offset]
    }
}

/// One row of the entry grid.
private struct StepEntryRow: View {
    @Binding var step: TestStep
    let unit: IntensityUnit
    let isCurrentStage: Bool
    let canDelete: Bool
    var focusedField: FocusState<NewTestView.Field?>.Binding
    let state: (NewTestViewModel.FieldKind) -> NewTestViewModel.FieldState
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(step.stepNumber)")
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .foregroundStyle(isCurrentStage ? Color.white : (step.isValid ? Color.accentColor : Color.secondary))
                .frame(width: 26, height: 26)
                .background(isCurrentStage ? Color.accentColor : (step.isValid ? Color.accentColor.opacity(0.14) : Color(.systemFill)))
                .clipShape(Circle())
                .accessibilityLabel("Step \(step.stepNumber)\(step.isValid ? ", complete" : "")")

            field(.intensity, text: $step.intensity, placeholder: unit.placeholder,
                  keyboard: unit == .pace ? .numbersAndPunctuation : .decimalPad,
                  label: unit.columnTitle)
            field(.heartRate, text: $step.heartRate, placeholder: "bpm", keyboard: .numberPad, label: "Heart rate")
            field(.lactate, text: $step.lactate, placeholder: "mmol/L", keyboard: .decimalPad, label: "Lactate")

            Button(action: onDelete) {
                Image(systemName: "minus.circle")
                    .font(.body)
                    .foregroundStyle(canDelete ? Color.secondary : Color.clear)
                    .frame(width: 26, height: 36)
            }
            .buttonStyle(.plain)
            .disabled(!canDelete)
            .accessibilityLabel("Delete step \(step.stepNumber)")
            .accessibilityHidden(!canDelete)
        }
    }

    private func field(_ kind: NewTestViewModel.FieldKind, text: Binding<String>, placeholder: String,
                       keyboard: UIKeyboardType, label: String) -> some View {
        let fieldID = NewTestView.Field(stepID: step.id, kind: kind)
        let isFocused = focusedField.wrappedValue == fieldID

        return TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .multilineTextAlignment(.center)
            .font(.system(.body, design: .rounded).weight(.medium))
            .monospacedDigit()
            .focused(focusedField, equals: fieldID)
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(Theme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(borderColor(for: state(kind), isFocused: isFocused), lineWidth: 1.5)
            )
            .accessibilityLabel("Step \(step.stepNumber) \(label)")
    }

    private func borderColor(for state: NewTestViewModel.FieldState, isFocused: Bool) -> Color {
        // Don't flag a value while it is still being typed.
        if isFocused { return Color.accentColor }
        switch state {
        case .invalid: return Theme.heart
        case .unlikely: return Theme.lt2
        case .empty, .ok: return Color.clear
        }
    }
}
