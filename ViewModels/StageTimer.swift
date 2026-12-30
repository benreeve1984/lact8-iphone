import SwiftUI
import AudioToolbox

/// Counts down each stage of a step test and signals when it is time to sample.
///
/// Time is derived from wall-clock dates, so the count stays right if the app
/// is backgrounded for a while mid-stage.
final class StageTimer: ObservableObject {
    @Published private(set) var stage = 1
    @Published private(set) var isRunning = false
    @Published private(set) var hasStarted = false
    @Published private(set) var now = Date()
    @Published var stageLength: TimeInterval

    private var runStart: Date?
    private var accumulated: TimeInterval = 0
    private var ticker: Timer?
    private var warnedThisStage = false

    /// Seconds before the end of a stage when the athlete should take a sample.
    static let sampleWindow: TimeInterval = 30

    init(stageMinutes: Int = AppSettings.stageLengthMinutes) {
        self.stageLength = TimeInterval(stageMinutes * 60)
    }

    deinit {
        ticker?.invalidate()
    }

    var elapsed: TimeInterval {
        guard isRunning, let runStart else { return accumulated }
        return accumulated + now.timeIntervalSince(runStart)
    }

    var remaining: TimeInterval { max(0, stageLength - elapsed) }

    var progress: Double {
        guard stageLength > 0 else { return 0 }
        return min(1, max(0, elapsed / stageLength))
    }

    var isInSampleWindow: Bool {
        hasStarted && remaining <= Self.sampleWindow
    }

    var remainingText: String {
        let seconds = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    func start() {
        guard !isRunning else { return }
        hasStarted = true
        isRunning = true
        now = Date()
        runStart = now
        setIdleTimerDisabled(true)
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func pause() {
        guard isRunning else { return }
        accumulated = elapsed
        runStart = nil
        isRunning = false
        stopTicker()
    }

    /// Moves straight to the next stage, e.g. when a stage is cut short.
    func skipToNextStage() {
        stage += 1
        accumulated = 0
        warnedThisStage = false
        if isRunning {
            now = Date()
            runStart = now
        }
        HapticManager.impact(style: .rigid)
    }

    func reset() {
        stopTicker()
        isRunning = false
        hasStarted = false
        stage = 1
        accumulated = 0
        runStart = nil
        warnedThisStage = false
        stageLength = TimeInterval(AppSettings.stageLengthMinutes * 60)
    }

    private func tick() {
        now = Date()

        // Catch up on every stage boundary crossed, including while backgrounded,
        // before deciding whether a sample warning is due for the stage now running.
        if isRunning, stageLength > 0, elapsed >= stageLength {
            let crossed = Int(elapsed / stageLength)
            accumulated -= Double(crossed) * stageLength
            stage += crossed
            warnedThisStage = false
            HapticManager.success()
            AudioServicesPlaySystemSound(1005)
        }

        if !warnedThisStage, remaining <= Self.sampleWindow, stageLength > Self.sampleWindow {
            warnedThisStage = true
            HapticManager.warning()
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
        setIdleTimerDisabled(false)
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        // Keep the screen awake while a stage is counting down.
        UIApplication.shared.isIdleTimerDisabled = disabled
    }
}
