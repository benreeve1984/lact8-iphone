import SwiftUI

/// Keys and helpers for the athlete's preferences.
enum AppSettings {
    static let hasSeenOnboarding = "hasSeenOnboarding"
    static let defaultSport = "defaultSport"
    static let zoneSystem = "preferredZoneSystem"
    static let stageMinutes = "stageMinutes"
    static let bodyWeightKg = "bodyWeightKg"

    static let defaultStageMinutes = 5

    static var sport: LactateTest.TestType {
        let raw = UserDefaults.standard.string(forKey: defaultSport) ?? ""
        return LactateTest.TestType(rawValue: raw) ?? .cycling
    }

    static var stageLengthMinutes: Int {
        let stored = UserDefaults.standard.integer(forKey: stageMinutes)
        return (1...15).contains(stored) ? stored : defaultStageMinutes
    }

    static var bodyWeight: Double? {
        let stored = UserDefaults.standard.double(forKey: bodyWeightKg)
        return stored > 0 ? stored : nil
    }

    /// The unit last used for a sport, so the form opens the way the athlete left it.
    static func unit(for sport: LactateTest.TestType) -> IntensityUnit {
        let raw = UserDefaults.standard.string(forKey: unitKey(sport)) ?? ""
        let options = IntensityUnit.options(for: sport)
        if let unit = IntensityUnit(rawValue: raw), options.contains(unit) { return unit }
        return IntensityUnit.defaultUnit(for: sport)
    }

    static func rememberUnit(_ unit: IntensityUnit, for sport: LactateTest.TestType) {
        UserDefaults.standard.set(unit.rawValue, forKey: unitKey(sport))
    }

    private static func unitKey(_ sport: LactateTest.TestType) -> String {
        "unit.\(sport.rawValue)"
    }
}

/// App-wide navigation: which tab is showing and any toast in flight.
final class AppRouter: ObservableObject {
    enum Tab: Hashable {
        case dashboard, newTest, history, settings
    }

    @Published var tab: Tab = .dashboard
    @Published private(set) var toast: String?

    private var toastTask: Task<Void, Never>?

    @MainActor
    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            toast = message
        }
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self?.toast = nil
            }
        }
    }
}
