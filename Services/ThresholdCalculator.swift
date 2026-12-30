import Foundation

/// How LT1 was located.
enum LT1Method: Equatable {
    /// The last step before lactate first rose by more than 0.3 mmol/L.
    case firstRise
    /// No clear rise, so the 2.0 mmol/L crossing was interpolated.
    case fixedLevel
}

struct ThresholdResult {
    let lt1: ThresholdPoint?
    let lt2: ThresholdPoint?
    var lt1Method: LT1Method? = nil
}

struct ThresholdPoint: Equatable {
    let intensity: Double
    let heartRate: Int
    let lactate: Double
}

/// Threshold calculation based on methodologies described in
/// "The Science of Maximal Athletic Development" by Alan Couzens
/// https://alancouzens.substack.com/
class ThresholdCalculator {
    func calculate(from steps: [TestStep]) -> ThresholdResult {
        let sortedSteps = steps
            .filter { $0.isValid }
            .sorted { ($0.intensityValue ?? 0) < ($1.intensityValue ?? 0) }

        guard sortedSteps.count >= ThresholdConstants.minimumStepsRequired else {
            return ThresholdResult(lt1: nil, lt2: nil)
        }

        // Calculate LT1 (first lactate rise exceeding threshold)
        let (lt1, method) = calculateLT1(from: sortedSteps)

        // Calculate LT2 using modified D-max method
        var lt2: ThresholdPoint?
        if let lt1Point = lt1 {
            lt2 = calculateLT2UsingDmax(from: sortedSteps, lt1: lt1Point)
        }

        return ThresholdResult(lt1: lt1, lt2: lt2, lt1Method: lt1 == nil ? nil : method)
    }

    /// Interpolated point where lactate first crosses a fixed level, e.g. the 4.0 mmol/L "OBLA" reference.
    func fixedLactatePoint(from steps: [TestStep], level: Double) -> ThresholdPoint? {
        let sortedSteps = steps
            .filter { $0.isValid }
            .sorted { ($0.intensityValue ?? 0) < ($1.intensityValue ?? 0) }
        guard sortedSteps.count >= 2 else { return nil }

        for i in 1..<sortedSteps.count {
            let prevLactate = sortedSteps[i-1].lactateValue ?? 0
            let currLactate = sortedSteps[i].lactateValue ?? 0
            if prevLactate < level && currLactate >= level {
                return interpolateThreshold(prev: sortedSteps[i-1], curr: sortedSteps[i], targetLactate: level)
            }
        }
        return nil
    }

    private func calculateLT1(from sortedSteps: [TestStep]) -> (ThresholdPoint?, LT1Method) {
        // Find the first rise in lactate exceeding the threshold
        for i in 1..<sortedSteps.count {
            let prevLactate = sortedSteps[i-1].lactateValue ?? 0
            let currLactate = sortedSteps[i].lactateValue ?? 0
            // Meters read to 0.1 mmol/L. Rounding stops binary floating point turning
            // a rise of exactly 0.3 (e.g. 1.5 - 1.2) into 0.30000000000000004.
            let lactateDiff = ((currLactate - prevLactate) * 100).rounded() / 100

            // First rise exceeding threshold indicates LT1
            if lactateDiff > ThresholdConstants.lactateRiseThreshold {
                // LT1 is the point BEFORE the rise (as per Couzens methodology)
                if let intensity = sortedSteps[i-1].intensityValue,
                   let heartRate = sortedSteps[i-1].heartRateValue,
                   let lactate = sortedSteps[i-1].lactateValue {
                    return (ThresholdPoint(
                        intensity: intensity,
                        heartRate: heartRate,
                        lactate: lactate
                    ), .firstRise)
                }
            }
        }

        // Fallback: if no clear rise, use fixed lactate level threshold
        let fallbackLevel = ThresholdConstants.fallbackLactateLevel
        for i in 1..<sortedSteps.count {
            let prevLactate = sortedSteps[i-1].lactateValue ?? 0
            let currLactate = sortedSteps[i].lactateValue ?? 0

            if prevLactate < fallbackLevel && currLactate >= fallbackLevel {
                return (interpolateThreshold(
                    prev: sortedSteps[i-1],
                    curr: sortedSteps[i],
                    targetLactate: fallbackLevel
                ), .fixedLevel)
            }
        }

        return (nil, .firstRise)
    }

    private func calculateLT2UsingDmax(from sortedSteps: [TestStep], lt1: ThresholdPoint) -> ThresholdPoint? {
        // Modified D-max: Find point with maximum perpendicular distance from line connecting LT1 to max
        guard let lastStep = sortedSteps.last,
              let maxLactate = lastStep.lactateValue,
              let maxIntensity = lastStep.intensityValue,
              maxIntensity > lt1.intensity else {
            return nil
        }

        // Only consider points strictly between LT1 and the final step. The end points
        // define the chord, so they cannot be the bend in it.
        let candidates: [(point: ThresholdPoint, signedDistance: Double)] = sortedSteps.compactMap { step in
            guard let intensity = step.intensityValue,
                  let lactate = step.lactateValue,
                  let heartRate = step.heartRateValue,
                  intensity > lt1.intensity, intensity < maxIntensity else { return nil }

            // Positive when the point sits below the LT1→max chord, which is where a
            // lactate curve bends. Points above the chord are noise, not a threshold.
            let distance = signedDistanceBelowLine(
                pointX: intensity,
                pointY: lactate,
                lineX1: lt1.intensity,
                lineY1: lt1.lactate,
                lineX2: maxIntensity,
                lineY2: maxLactate
            )
            return (ThresholdPoint(intensity: intensity, heartRate: heartRate, lactate: lactate), distance)
        }

        // The bend must sit clearly below the chord. Requiring a real gap (in mmol/L) stops
        // rounding noise on a straight line, or a curve that bends the wrong way, from
        // producing an LT2 the data does not support.
        let slope = (maxLactate - lt1.lactate) / (maxIntensity - lt1.intensity)
        return candidates
            .filter { candidate in
                let chordLactate = lt1.lactate + slope * (candidate.point.intensity - lt1.intensity)
                return chordLactate - candidate.point.lactate >= ThresholdCalculator.minimumChordGap
            }
            .max(by: { $0.signedDistance < $1.signedDistance })?
            .point
    }

    /// Smallest gap below the LT1→final chord, in mmol/L, that counts as a bend.
    static let minimumChordGap = 0.05

    private func signedDistanceBelowLine(pointX: Double, pointY: Double,
                                         lineX1: Double, lineY1: Double,
                                         lineX2: Double, lineY2: Double) -> Double {
        // Perpendicular distance from point to line, positive below the line
        let A = lineY2 - lineY1
        let B = lineX1 - lineX2
        let C = lineX2 * lineY1 - lineX1 * lineY2

        let denominator = sqrt(A * A + B * B)
        guard denominator > 0 else { return 0 }

        return (A * pointX + B * pointY + C) / denominator
    }

    private func interpolateThreshold(prev: TestStep, curr: TestStep, targetLactate: Double) -> ThresholdPoint? {
        guard let prevIntensity = prev.intensityValue,
              let currIntensity = curr.intensityValue,
              let prevHR = prev.heartRateValue,
              let currHR = curr.heartRateValue,
              let prevLactate = prev.lactateValue,
              let currLactate = curr.lactateValue else {
            return nil
        }

        let lactateDiff = currLactate - prevLactate
        guard lactateDiff != 0 else {
            return ThresholdPoint(
                intensity: prevIntensity,
                heartRate: prevHR,
                lactate: prevLactate
            )
        }

        let ratio = (targetLactate - prevLactate) / lactateDiff
        let intensity = prevIntensity + (currIntensity - prevIntensity) * ratio
        let heartRate = Int((Double(prevHR) + Double(currHR - prevHR) * ratio).rounded())

        return ThresholdPoint(
            intensity: intensity,
            heartRate: heartRate,
            lactate: targetLactate
        )
    }
}
