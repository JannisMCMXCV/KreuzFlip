import CoreHaptics
import Foundation

/// Only noticeable on a real iPhone, nothing happens in the simulator.
final class Haptics {
    static let shared = Haptics()

    private var engine: CHHapticEngine?
    private var holdPlayer: CHHapticPatternPlayer?
    private var tickPlayer: CHHapticPatternPlayer?

    private init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = false
        engine?.playsHapticsOnly = true
    }

    private func transient(_ time: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: time)
    }

    private func buzz(_ time: Double, _ duration: Double, _ intensity: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.35)
        ], relativeTime: time, duration: duration)
    }

    @discardableResult
    private func play(_ events: [CHHapticEvent]) -> CHHapticPatternPlayer? {
        guard let engine else { return nil }
        do {
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
            return player
        } catch {
            return nil
        }
    }

    /// One full half turn.
    func tick() {
        // The click often fires in quick succession, so the player is reused.
        guard let engine else { return }
        do {
            try engine.start()
            try tickPlayer?.start(atTime: CHHapticTimeImmediate)
            if tickPlayer != nil { return }
        } catch {
            tickPlayer = nil
        }
        tickPlayer = play([transient(0, 0.55, 0.75)])
    }

    /// “..” = not possible.
    func no() {
        play([transient(0, 1, 0.3), transient(0.13, 1, 0.3)])
    }

    /// “-..” with rising strength, times relative to the start of the pattern.
    func startHold() {
        stopHold()
        holdPlayer = play([buzz(0, 0.18, 0.45), buzz(0.2, 0.07, 0.7), buzz(0.32, 0.08, 1)])
    }

    func stopHold() {
        try? holdPlayer?.stop(atTime: CHHapticTimeImmediate)
        holdPlayer = nil
    }

    /// A light “tic” for every step of the win cascade.
    func win(times: [Double]) {
        play(times.map { transient($0, 0.6, 0.8) })
    }
}
