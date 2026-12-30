import Foundation

/// A single plain-English observation about a test.
struct Insight: Identifiable, Equatable {
    enum Tone { case positive, neutral, caution }

    let id: String
    let icon: String
    let title: String
    let detail: String
    let tone: Tone
}

/// How a test compares with the one before it.
struct TestComparison {
    let previous: LactateTest
    let days: Int
    let lt1Change: String?
    let lt2Change: String?
    /// Positive when the threshold moved to a higher intensity.
    let lt1Improved: Bool?
    let lt2Improved: Bool?

    init?(current: LactateTest, previous: LactateTest?) {
        guard let previous,
              previous.unit.dimension == current.unit.dimension else { return nil }
        self.previous = previous
        self.days = max(0, Calendar.current.dateComponents([.day], from: previous.testDate, to: current.testDate).day ?? 0)

        let unit = current.unit
        if let old = previous.lt1Intensity, let new = current.lt1Intensity {
            lt1Change = unit.formatDelta(from: old, to: new)
            lt1Improved = lt1Change == "no change" ? nil : new > old
        } else {
            lt1Change = nil
            lt1Improved = nil
        }
        if let old = previous.lt2Intensity, let new = current.lt2Intensity {
            lt2Change = unit.formatDelta(from: old, to: new)
            lt2Improved = lt2Change == "no change" ? nil : new > old
        } else {
            lt2Change = nil
            lt2Improved = nil
        }
    }
}

/// Everything the report shows beyond the raw numbers: reference markers,
/// training takeaways, and honest notes on how far to trust the result.
struct TestAnalysis {
    let test: LactateTest
    let points: [DataPoint]
    let lt1: ThresholdPoint?
    let lt2: ThresholdPoint?
    let lt1Method: LT1Method?
    /// Interpolated 4.0 mmol/L crossing, the fixed "OBLA" marker many labs report.
    let obla: ThresholdPoint?
    let peakLactate: Double?
    let peakHeartRate: Int?
    let takeaways: [Insight]
    let qualityNotes: [Insight]

    /// LT1 as a fraction of LT2 intensity.
    var thresholdRatio: Double? {
        guard let lt1, let lt2, lt2.intensity > 0 else { return nil }
        return lt1.intensity / lt2.intensity
    }

    /// Max heart rate used for zone ceilings: the highest seen in the test when the
    /// athlete clearly went past LT2, otherwise an estimate.
    var zoneMaxHeartRate: Int? {
        guard let lt2 else { return nil }
        if let peak = peakHeartRate, peak >= lt2.heartRate + 5 { return peak }
        return Int((Double(lt2.heartRate) * 1.1).rounded())
    }

    var zoneMaxHeartRateIsMeasured: Bool {
        guard let lt2, let peak = peakHeartRate else { return false }
        return peak >= lt2.heartRate + 5
    }

    func zoneRows(system: ZoneSystem) -> [ZoneRow] {
        guard let lt1, let lt2 else { return [] }
        return TrainingZoneCalculator.zoneRows(lt1: lt1, lt2: lt2, maxHR: zoneMaxHeartRate, system: system)
    }

    init(test: LactateTest) {
        self.test = test
        let points = test.points
        self.points = points
        self.lt1 = test.lt1
        self.lt2 = test.lt2

        let calculator = ThresholdCalculator()
        let recalculated = calculator.calculate(from: test.validSteps)
        // Only describe the method when it reproduces the stored threshold.
        if let stored = test.lt1, let fresh = recalculated.lt1,
           abs(stored.intensity - fresh.intensity) < 0.0001 {
            self.lt1Method = recalculated.lt1Method
        } else {
            self.lt1Method = nil
        }

        self.obla = calculator.fixedLactatePoint(from: test.validSteps, level: 4.0)
        self.peakLactate = points.map(\.lactate).max()
        self.peakHeartRate = points.map(\.heartRate).max()

        self.takeaways = Self.makeTakeaways(test: test, obla: obla)
        self.qualityNotes = Self.makeQualityNotes(test: test, points: points, lt1Method: lt1Method)
    }

    // MARK: - Takeaways

    private static func makeTakeaways(test: LactateTest, obla: ThresholdPoint?) -> [Insight] {
        let unit = test.unit
        var result: [Insight] = []

        guard let lt1 = test.lt1 else {
            result.append(Insight(
                id: "no-lt1",
                icon: "questionmark.circle",
                title: "No threshold found",
                detail: (test.points.first?.lactate ?? 0) >= 2.0
                    ? "Lactate was already at 2.0 mmol/L or more on the first step and never rose by more than 0.3 mmol/L between steps, so there is no clear rise to mark. Start easier and check the first sample."
                    : "Lactate never rose by more than 0.3 mmol/L between steps or reached 2.0 mmol/L. The test probably stopped too early. Add harder steps until lactate climbs clearly.",
                tone: .caution
            ))
            return result
        }

        result.append(Insight(
            id: "easy",
            icon: "leaf.fill",
            title: "Easy and long days",
            detail: "Stay at or under \(unit.formatWithUnit(lt1.intensity)), about \(lt1.heartRate) bpm. Below LT1 lactate sits near baseline, so this is where most endurance volume belongs.",
            tone: .positive
        ))

        guard let lt2 = test.lt2 else {
            result.append(Insight(
                id: "no-lt2",
                icon: "questionmark.circle",
                title: "LT2 not located",
                detail: test.points.filter({ $0.intensity > lt1.intensity }).count >= 2
                    ? "Above LT1 the readings do not bend upwards the way a lactate curve normally does, so there is no reliable point to call LT2. Check the samples after LT1, or retest."
                    : "D-max needs at least two steps above LT1 to find where the curve bends. Extend the test by a couple of harder steps next time.",
                tone: .caution
            ))
            return result
        }

        result.append(Insight(
            id: "threshold",
            icon: "flame.fill",
            title: "Threshold sessions",
            detail: "Sustained hard efforts sit around \(unit.formatWithUnit(lt2.intensity)), about \(lt2.heartRate) bpm. Above this lactate accumulates quickly and the effort gets hard to hold.",
            tone: .neutral
        ))

        if lt2.intensity > 0 {
            let ratio = lt1.intensity / lt2.intensity
            let percent = Int((ratio * 100).rounded())
            let reading = "This is the gap between your easy ceiling and your threshold. Read it alongside the two numbers themselves: it rises when LT1 improves, but also when LT2 drops."
            let tone = Insight.Tone.neutral
            result.append(Insight(
                id: "ratio",
                icon: "arrow.left.and.right",
                title: "LT1 is \(percent)% of LT2",
                detail: reading,
                tone: tone
            ))
        }

        if unit == .watts, let weight = test.bodyWeightKg, weight > 0 {
            result.append(Insight(
                id: "wkg",
                icon: "scalemass.fill",
                title: String(format: "%.2f W/kg at LT2", lt2.intensity / weight),
                detail: String(format: "LT1 is %.2f W/kg, using a body weight of %.1f kg.", lt1.intensity / weight, weight),
                tone: .neutral
            ))
        }

        if let obla {
            result.append(Insight(
                id: "obla",
                icon: "ruler",
                title: "4 mmol/L reference: \(unit.formatWithUnit(obla.intensity))",
                detail: "Lactate crossed the fixed 4.0 mmol/L mark (OBLA) at about \(obla.heartRate) bpm. Many labs quote this, so it is handy for comparing with older results.",
                tone: .neutral
            ))
        }

        return result
    }

    // MARK: - Data quality

    private static func makeQualityNotes(test: LactateTest, points: [DataPoint], lt1Method: LT1Method?) -> [Insight] {
        var notes: [Insight] = []
        guard !points.isEmpty else { return notes }
        let unit = test.unit

        let incomplete = test.incompleteSteps
        if !incomplete.isEmpty {
            let list = incomplete.map { String($0.stepNumber) }.joined(separator: ", ")
            notes.append(Insight(
                id: "incomplete",
                icon: "rectangle.dashed",
                title: "Step\(incomplete.count == 1 ? "" : "s") \(list) left out",
                detail: "A value is missing or unreadable, so the analysis skips \(incomplete.count == 1 ? "it" : "them"). The steps either side are then compared directly, which can shift LT1. Edit the test to fill the gap.",
                tone: .caution
            ))
        }

        func caution(_ id: String, _ icon: String, _ title: String, _ detail: String) {
            notes.append(Insight(id: id, icon: icon, title: title, detail: detail, tone: .caution))
        }

        // Typo-sized values
        var suspicious: [String] = []
        for point in points {
            if let range = unit.plausibleRange, !range.contains(point.intensity) {
                suspicious.append("step \(point.stepNumber) \(unit.columnTitle.lowercased()) \(unit.formatWithUnit(point.intensity))")
            }
            if !(30...250).contains(point.heartRate) {
                suspicious.append("step \(point.stepNumber) heart rate \(point.heartRate) bpm")
            }
            if !(0.3...30).contains(point.lactate) {
                suspicious.append("step \(point.stepNumber) lactate \(String(format: "%.1f", point.lactate)) mmol/L")
            }
        }
        if !suspicious.isEmpty {
            caution("range", "exclamationmark.triangle.fill", "Check for typos",
                    "These values look unlikely: \(suspicious.joined(separator: ", ")).")
        }

        if Set(points.map(\.intensity)).count < points.count {
            caution("duplicate", "square.on.square", "Repeated intensity",
                    "Two steps share the same \(unit.columnTitle.lowercased()). Each step should be harder than the last.")
        }

        if points.count < 5 {
            caution("few-steps", "list.number", "Only \(points.count) complete steps",
                    "Six to eight steps bracket the thresholds more tightly and make LT2 less sensitive to one reading.")
        }

        if let peak = points.map(\.lactate).max(), peak < 4.0 {
            caution("low-peak", "arrow.up.to.line", String(format: "Peak lactate was only %.1f mmol/L", peak),
                    "The test may have stopped before lactate rose steeply. D-max anchors on the final step, so LT2 could sit higher than shown.")
        }

        if let first = points.first, first.lactate > 2.0 {
            caution("high-baseline", "drop.triangle", String(format: "First reading was high (%.1f mmol/L)", first.lactate),
                    "Common causes are starting too hard, a recent meal, or sweat on the sample. Wipe the finger dry and start easier next time.")
        }

        if let lt1 = test.lt1, let first = points.first, lt1Method == .firstRise,
           abs(lt1.intensity - first.intensity) < 0.0001 {
            caution("lt1-first-step", "1.circle", "LT1 landed on the first step",
                    "Lactate rose straight after the first step, so there is no flat baseline below it and true LT1 may be lower. Start a step or two easier next time.")
        }

        if lt1Method == .fixedLevel {
            notes.append(Insight(
                id: "fallback",
                icon: "info.circle",
                title: "LT1 uses the 2.0 mmol/L fallback",
                detail: "No single step raised lactate by more than 0.3 mmol/L, so LT1 is the interpolated point where lactate crossed 2.0 mmol/L.",
                tone: .neutral
            ))
        }

        // Lactate falling once it has started to climb usually means a bad sample.
        if let lt1 = test.lt1 {
            let rising = points.filter { $0.intensity > lt1.intensity }
            for (previous, current) in zip(rising, rising.dropFirst()) where ((previous.lactate - current.lactate) * 100).rounded() / 100 >= 0.3 {
                caution("dip-\(current.stepNumber)", "arrow.down.right", "Lactate dipped at step \(current.stepNumber)",
                        String(format: "It fell from %.1f to %.1f mmol/L while intensity rose. One of those samples is probably off, so re-sample when a reading looks wrong.", previous.lactate, current.lactate))
                break
            }
        }

        for (previous, current) in zip(points, points.dropFirst()) where current.heartRate < previous.heartRate {
            caution("hr-drop", "heart.slash", "Heart rate fell at step \(current.stepNumber)",
                    "Heart rate normally climbs with every step. Check the strap contact or the value you entered.")
            break
        }

        let enteredOrder = test.steps.compactMap { $0.isValid ? $0.intensityValue : nil }
        if enteredOrder != enteredOrder.sorted() {
            notes.append(Insight(
                id: "resorted",
                icon: "arrow.up.arrow.down",
                title: "Steps were re-ordered",
                detail: "They were not entered from easiest to hardest, so the analysis sorted them by intensity.",
                tone: .neutral
            ))
        }

        return notes
    }
}
