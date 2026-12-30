import Foundation

/// Constants for training zone calculations.
/// See TrainingZoneCalculator for how each maps to chapter 6 of Alan Couzens' book.
enum ZoneConstants {

    // MARK: - Touretski's 7 zones

    enum Touretski {
        /// The gap between the two thresholds is split into this many parts: A2 is the
        /// bottom one, AT the top one, and the middle is avoided.
        static let gapDivisions: Double = 3.0

        /// Lactate tolerance and production sit at 95-100% of max heart rate.
        static let nearMaxFraction: Double = 0.95

        /// Speed work sits at 80-85% of max heart rate.
        static let speedLowerFraction: Double = 0.80
        static let speedUpperFraction: Double = 0.85
    }

    // MARK: - Couzens' 8 zones

    enum Couzens {
        /// In power or pace, this fraction of the LT1 to LT2 gap stands in for 10 bpm.
        static let zoneOffsetDivisor: Double = 4.0
    }

    // MARK: - Heart rate

    enum HeartRate {
        /// Width in bpm of the zones either side of each threshold, and of zone 6 below max.
        static let standardOffset: Int = 10
    }
}
