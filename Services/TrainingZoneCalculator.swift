import Foundation

public struct TrainingZone {
    /// How much of the lower/upper pair means anything.
    enum Span {
        /// A normal range from lower to upper.
        case closed
        /// Everything above the lower bound; the upper bound is only a rough estimate.
        case openEnded
        /// No range at all. Short, fast work is set by heart rate and lactate,
        /// not by a power or pace band.
        case none
    }

    let name: String
    let lowerBound: Double
    let upperBound: Double
    let color: String
    let description: String
    var span: Span = .closed
}

public enum ZoneSystem: String, CaseIterable, Identifiable {
    case threeZone = "3-Zone (Simple)"
    case touretski = "7-Zone (Touretski)"
    case couzens = "8-Zone (Couzens)"

    public var id: String { rawValue }

    /// Stable key used in settings (matches the values 1.0 stored).
    var storageKey: String {
        switch self {
        case .threeZone: return "threeZone"
        case .touretski: return "touretski"
        case .couzens: return "couzens"
        }
    }

    init(storageKey: String) {
        self = ZoneSystem.allCases.first { $0.storageKey == storageKey } ?? .threeZone
    }

    var summary: String {
        switch self {
        case .threeZone: return "Easy, moderate and hard, split at LT1 and LT2."
        case .touretski: return "Gennadi Touretski's seven zones, as Alan Couzens describes them, anchored on LT1 and LT2."
        case .couzens: return "Alan Couzens' eight zones with individual thresholds."
        }
    }
}

/// One training zone with both its intensity and heart-rate range.
struct ZoneRow: Identifiable {
    let id: Int
    let name: String
    let detail: String
    let colorName: String
    let intensityLower: Double
    let intensityUpper: Double
    let heartRateLower: Int?
    let heartRateUpper: Int?
    var span: TrainingZone.Span = .closed

    /// True for a top zone with no real ceiling; its upper bound is only an estimate.
    var isOpenEnded: Bool { span == .openEnded }

    /// The intensity range in the test's unit, or nil for zones that have none.
    func intensityText(unit: IntensityUnit) -> String? {
        switch span {
        case .closed: return unit.formatRange(lower: intensityLower, upper: intensityUpper)
        case .openEnded: return unit.formatOpenRange(lower: intensityLower)
        case .none: return nil
        }
    }

    var heartRateText: String? {
        guard let lower = heartRateLower, let upper = heartRateUpper else { return nil }
        // Thresholds that sit close together can make a formula's range run backwards.
        // Show nothing rather than a made-up range.
        guard upper >= lower else { return nil }
        let low = max(0, lower)
        let high = upper
        return low <= 0 ? "below \(high)" : "\(low)–\(high)"
    }
}

/// Training zones as set out in chapter 6 of "The Science of Maximal Athletic
/// Development" by Alan Couzens (https://alancouzens.substack.com/).
///
/// The chapter defines zones by heart rate and lactate relative to the aerobic
/// threshold (AeT, here LT1) and anaerobic threshold (AnT, here LT2):
///
/// - Couzens' 8 zones (table 6.4): 0 below AeT-10 bpm, 1 AeT-10 to AeT, 2 AeT to AeT+10,
///   3 the gap up to AnT-10, 4 AnT-10 to AnT, 5 AnT to max, 6 max-10 to max,
///   7 (speed) AeT+10 to AnT with lactate capped at AnT.
/// - Touretski's 7 zones (table 6.3 and the text under it): A1 below the first threshold,
///   A2 just above it, AT just below the second threshold, with the gap between the
///   thresholds split in three and the middle avoided; MVO2, LT, LP and Sp above the second.
///
/// The chapter gives no power or pace formulas. Power and pace bands here are this app's
/// translation: a quarter of the LT1 to LT2 gap stands in for 10 bpm (which reproduces the
/// chapter's worked example for zones 2 to 4), and zones that are short, fast efforts get
/// no band at all.
class TrainingZoneCalculator {

    static func calculateZones(lt1: Double, lt2: Double, system: ZoneSystem) -> [TrainingZone] {
        switch system {
        case .threeZone:
            return calculateThreeZoneSystem(lt1: lt1, lt2: lt2)
        case .touretski:
            return calculateTouretskiSystem(lt1: lt1, lt2: lt2)
        case .couzens:
            return calculateCouzensSystem(lt1: lt1, lt2: lt2)
        }
    }

    private static func calculateThreeZoneSystem(lt1: Double, lt2: Double) -> [TrainingZone] {
        let maxEstimate = lt2 * ThresholdConstants.maxIntensityFromLT2Multiplier

        return [
            TrainingZone(name: "Zone 1 - Easy", lowerBound: 0, upperBound: lt1, color: "green",
                         description: "Below first threshold - Easy aerobic work"),
            TrainingZone(name: "Zone 2 - Moderate", lowerBound: lt1, upperBound: lt2, color: "yellow",
                         description: "Between thresholds - Steady/threshold work"),
            TrainingZone(name: "Zone 3 - Hard", lowerBound: lt2, upperBound: maxEstimate, color: "red",
                         description: "Above second threshold - VO2max/anaerobic work", span: .openEnded)
        ]
    }

    private static func calculateTouretskiSystem(lt1: Double, lt2: Double) -> [TrainingZone] {
        let maxEstimate = lt2 * ThresholdConstants.maxIntensityFromLT2Multiplier
        let third = max(0, lt2 - lt1) / ZoneConstants.Touretski.gapDivisions

        return [
            TrainingZone(name: "A1 - Easy Aerobic", lowerBound: 0, upperBound: lt1, color: "lightblue",
                         description: "Below the first threshold (1-2 mmol/L). Most training belongs here."),
            TrainingZone(name: "A2 - Aerobic", lowerBound: lt1, upperBound: lt1 + third, color: "green",
                         description: "Just above the first threshold (2-3 mmol/L)"),
            TrainingZone(name: "AT - Threshold", lowerBound: lt2 - third, upperBound: lt2, color: "yellow",
                         description: "Just below the second threshold (3-5 mmol/L). The middle of the gap is avoided."),
            TrainingZone(name: "MVO2 - Max Aerobic", lowerBound: lt2, upperBound: maxEstimate, color: "orange",
                         description: "Above the second threshold (5-10 mmol/L)", span: .openEnded),
            TrainingZone(name: "LT - Lactate Tolerance", lowerBound: lt2, upperBound: maxEstimate, color: "red",
                         description: "Near-maximal repeats (8-15 mmol/L). Set by effort, not a power or pace band.", span: .none),
            TrainingZone(name: "LP - Lactate Production", lowerBound: lt2, upperBound: maxEstimate, color: "darkred",
                         description: "Short all-out efforts (8-12 mmol/L). Set by effort, not a power or pace band.", span: .none),
            TrainingZone(name: "SP - Speed", lowerBound: lt2, upperBound: maxEstimate, color: "purple",
                         description: "Very short, fast reps with full rest (3-6 mmol/L). Heart rate and lactate stay low.", span: .none)
        ]
    }

    private static func calculateCouzensSystem(lt1: Double, lt2: Double) -> [TrainingZone] {
        // The chapter sets these zones 10 bpm either side of each threshold. In power or
        // pace, a quarter of the gap between the thresholds stands in for 10 bpm.
        let zoneOffset = max(0, lt2 - lt1) / ZoneConstants.Couzens.zoneOffsetDivisor
        let maxEstimate = lt2 + zoneOffset

        return [
            TrainingZone(name: "Zone 0 - Active Recovery", lowerBound: 0, upperBound: max(0, lt1 - zoneOffset), color: "lightgray",
                         description: "As easy as you like - movement for recovery"),
            TrainingZone(name: "Zone 1 - Easy Aerobic", lowerBound: max(0, lt1 - zoneOffset), upperBound: lt1, color: "lightgreen",
                         description: "Easy aerobic - the bulk of training"),
            TrainingZone(name: "Zone 2 - Steady Endurance", lowerBound: lt1, upperBound: lt1 + zoneOffset, color: "green",
                         description: "Steady endurance - first tier of fast oxidative fibers"),
            TrainingZone(name: "Zone 3 - Moderate Aerobic", lowerBound: lt1 + zoneOffset, upperBound: lt2 - zoneOffset, color: "yellow",
                         description: "No man's land - avoid unless it is your race pace"),
            TrainingZone(name: "Zone 4 - Threshold", lowerBound: lt2 - zoneOffset, upperBound: lt2, color: "orange",
                         description: "Threshold training - aerobic power"),
            TrainingZone(name: "Zone 5 - Max VO2", lowerBound: lt2, upperBound: maxEstimate, color: "red",
                         description: "Above the second threshold - maximal aerobic power", span: .openEnded),
            TrainingZone(name: "Zone 6 - Lactate Tolerance", lowerBound: lt2, upperBound: maxEstimate, color: "darkred",
                         description: "Lactate tolerance/production - near-maximal efforts, set by effort not a band", span: .none),
            TrainingZone(name: "Zone 7 - Speed", lowerBound: lt2, upperBound: maxEstimate, color: "purple",
                         description: "Easy speed - short, fast reps with lactate kept at or under the LT2 level", span: .none)
        ]
    }

    static func getHeartRateZones(lt1HR: Int, lt2HR: Int, maxHR: Int, system: ZoneSystem) -> [TrainingZone] {
        let lt1 = Double(lt1HR)
        let lt2 = Double(lt2HR)
        let max = Double(maxHR)

        switch system {
        case .threeZone:
            return [
                TrainingZone(name: "Zone 1 - Easy", lowerBound: 0, upperBound: lt1, color: "green",
                             description: "Below first threshold"),
                TrainingZone(name: "Zone 2 - Moderate", lowerBound: lt1, upperBound: lt2, color: "yellow",
                             description: "Between thresholds"),
                TrainingZone(name: "Zone 3 - Hard", lowerBound: lt2, upperBound: max, color: "red",
                             description: "Above second threshold")
            ]

        case .touretski:
            let third = Swift.max(0, lt2 - lt1) / ZoneConstants.Touretski.gapDivisions
            let nearMax = max * ZoneConstants.Touretski.nearMaxFraction

            return [
                TrainingZone(name: "A1", lowerBound: 0, upperBound: lt1, color: "lightblue",
                             description: "Below the first threshold"),
                TrainingZone(name: "A2", lowerBound: lt1, upperBound: lt1 + third, color: "green",
                             description: "Just above the first threshold"),
                TrainingZone(name: "AT", lowerBound: lt2 - third, upperBound: lt2, color: "yellow",
                             description: "Just below the second threshold"),
                TrainingZone(name: "MVO2", lowerBound: lt2, upperBound: max, color: "orange",
                             description: "Above the second threshold"),
                TrainingZone(name: "LT", lowerBound: nearMax, upperBound: max, color: "red",
                             description: "95-100% of max"),
                TrainingZone(name: "LP", lowerBound: nearMax, upperBound: max, color: "darkred",
                             description: "95-100% of max"),
                TrainingZone(name: "SP", lowerBound: max * ZoneConstants.Touretski.speedLowerFraction,
                             upperBound: max * ZoneConstants.Touretski.speedUpperFraction, color: "purple",
                             description: "80-85% of max")
            ]

        case .couzens:
            let offset = Double(ZoneConstants.HeartRate.standardOffset)

            return [
                TrainingZone(name: "Zone 0", lowerBound: 0, upperBound: lt1 - offset, color: "lightgray",
                             description: "Below AeT-10"),
                TrainingZone(name: "Zone 1", lowerBound: lt1 - offset, upperBound: lt1, color: "lightgreen",
                             description: "AeT-10 to AeT"),
                TrainingZone(name: "Zone 2", lowerBound: lt1, upperBound: lt1 + offset, color: "green",
                             description: "AeT to AeT+10"),
                TrainingZone(name: "Zone 3", lowerBound: lt1 + offset, upperBound: lt2 - offset, color: "yellow",
                             description: "Between zone 2 and zone 4"),
                TrainingZone(name: "Zone 4", lowerBound: lt2 - offset, upperBound: lt2, color: "orange",
                             description: "AnT-10 to AnT"),
                TrainingZone(name: "Zone 5", lowerBound: lt2, upperBound: max, color: "red",
                             description: "AnT to max"),
                TrainingZone(name: "Zone 6", lowerBound: max - offset, upperBound: max, color: "darkred",
                             description: "Max-10 to max"),
                TrainingZone(name: "Zone 7", lowerBound: lt1 + offset, upperBound: lt2, color: "purple",
                             description: "AeT+10 to AnT")
            ]
        }
    }

    static func zoneRows(lt1: ThresholdPoint, lt2: ThresholdPoint, maxHR: Int?, system: ZoneSystem) -> [ZoneRow] {
        let intensityZones = calculateZones(lt1: lt1.intensity, lt2: lt2.intensity, system: system)
        let heartRateZones = maxHR.map {
            getHeartRateZones(lt1HR: lt1.heartRate, lt2HR: lt2.heartRate, maxHR: $0, system: system)
        }

        return intensityZones.enumerated().map { index, zone in
            let hr = heartRateZones.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return ZoneRow(
                id: index,
                name: zone.name,
                detail: zone.description,
                colorName: zone.color,
                intensityLower: zone.lowerBound,
                intensityUpper: zone.upperBound,
                heartRateLower: hr.map { Int($0.lowerBound.rounded()) },
                heartRateUpper: hr.map { Int($0.upperBound.rounded()) },
                span: zone.span
            )
        }
    }
}
