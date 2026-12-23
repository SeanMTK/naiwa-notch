import AppKit
import Foundation

struct RainNoisePreferences: Codable, Equatable {
    var enabled: Bool = false
    var volume: Double = 0.45

    private static let key = "rainNoise.preferences.v1"

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key),
              var decoded = try? JSONDecoder().decode(Self.self, from: data) else {
            return Self()
        }
        decoded.volume = min(1, max(0, decoded.volume))
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        var clamped = self
        clamped.volume = min(1, max(0, volume))
        defaults.set(try? JSONEncoder().encode(clamped), forKey: Self.key)
    }
}

/// Original procedural rain white-noise engine (100% local offline synthesis, zero third-party
/// audio dependencies, seamless equal-power loop crossfade, smooth fade-in/out, zero background CPU when off).
@MainActor
final class RainAmbienceController {
    private let defaults: UserDefaults
    private(set) var preferences: RainNoisePreferences
    private(set) var scene = WindowScene(light: .day, sky: .clear)
    private(set) var suspended = false
    private(set) var currentGain: Double = 0

    /// Disable actual hardware sound playback during automated tests while keeping full state logic active.
    var audioEnabled = true
    var onChange: (() -> Void)?

    private var sound: NSSound?
    private var cachedWav: Data?
    private var fadeTimer: Timer?
    private var lastTick: TimeInterval = 0

    var isRainyScene: Bool {
        scene.sky == .rain || scene.sky == .storm
    }

    var shouldPlay: Bool {
        preferences.enabled && isRainyScene && !suspended && preferences.volume > 0.001
    }

    var isPlaying: Bool {
        sound?.isPlaying == true || currentGain > 0.001
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.preferences = RainNoisePreferences.load(from: defaults)
    }

    func setEnabled(_ enabled: Bool) {
        guard preferences.enabled != enabled else { return }
        preferences.enabled = enabled
        preferences.save(to: defaults)
        syncPlayback()
        onChange?()
    }

    func setVolume(_ volume: Double) {
        let clamped = min(1, max(0, volume))
        guard abs(preferences.volume - clamped) > 0.001 else { return }
        preferences.volume = clamped
        preferences.save(to: defaults)
        syncPlayback()
        onChange?()
    }

    func update(scene: WindowScene) {
        guard self.scene != scene else { return }
        self.scene = scene
        syncPlayback()
    }

    func setSuspended(_ value: Bool) {
        guard suspended != value else { return }
        suspended = value
        if value {
            stopImmediate()
        } else {
            syncPlayback()
        }
    }

    func stopImmediate() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        currentGain = 0
        sound?.stop()
        sound = nil
    }

    private var targetGain: Double {
        shouldPlay ? preferences.volume : 0
    }

    private func syncPlayback() {
        let target = targetGain
        if target > 0.001 {
            ensurePlaying()
        }
        if abs(currentGain - target) < 0.002 {
            currentGain = target
            applyGain()
            if target <= 0.001 { stopImmediate() }
            return
        }
        guard fadeTimer == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let now = ProcessInfo.processInfo.systemUptime
                let dt = max(0.01, min(0.2, now - self.lastTick))
                self.lastTick = now
                let goal = self.targetGain
                let fadeDuration = goal > self.currentGain ? 1.5 : 1.2
                let step = dt / fadeDuration
                if self.currentGain < goal {
                    self.currentGain = min(goal, self.currentGain + step)
                } else {
                    self.currentGain = max(goal, self.currentGain - step)
                }
                self.applyGain()
                if abs(self.currentGain - goal) < 0.002 {
                    self.currentGain = goal
                    self.applyGain()
                    timer.invalidate()
                    self.fadeTimer = nil
                    if goal <= 0.001 {
                        self.sound?.stop()
                        self.sound = nil
                    }
                }
            }
        }
        fadeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func ensurePlaying() {
        guard audioEnabled else { return }
        if sound == nil {
            let wav = cachedWav ?? Self.synthesizeRainWAV()
            cachedWav = wav
            if let s = NSSound(data: wav) {
                s.loops = true
                s.volume = Float(currentGain)
                s.play()
                sound = s
            }
        } else if sound?.isPlaying != true {
            sound?.volume = Float(currentGain)
            sound?.play()
        }
    }

    private func applyGain() {
        // Perceptual curve (quadratic-ish) so low volume sliders feel smooth & gentle
        let perceptual = Float(pow(currentGain, 1.35) * 0.55)
        sound?.volume = perceptual
    }

    /// Synthesizes a 10-second stereo 24 kHz 16-bit PCM seamless gentle rain WAV buffer.
    /// Original procedural audio (pink-filtered steady rain + slow organic breeze swell + soft
    /// damped raindrop taps + equal-power 1s loop crossfade).
    static func synthesizeRainWAV(duration: Double = 10.0, sampleRate: Int = 24000) -> Data {
        let fadeSamples = sampleRate // 1.0s crossfade region
        let loopSamples = Int(duration * Double(sampleRate))
        let totalGen = loopSamples + fadeSamples

        var seed: UInt64 = 0x5EED_2026_A1B2
        @inline(__always) func randSigned() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let u = Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
            return u * 2.0 - 1.0
        }

        var left = [Double](repeating: 0, count: totalGen)
        var right = [Double](repeating: 0, count: totalGen)

        // Paul Kellet's 3-pole pink noise filter per channel for warm, silky rainfall texture
        var b0L = 0.0, b1L = 0.0, b2L = 0.0, lpL = 0.0
        var b0R = 0.0, b1R = 0.0, b2R = 0.0, lpR = 0.0

        for i in 0..<totalGen {
            let t = Double(i) / Double(sampleRate)
            let wL = randSigned()
            let wR = randSigned()
            b0L = 0.99765 * b0L + wL * 0.0990460
            b1L = 0.96300 * b1L + wL * 0.2965164
            b2L = 0.57000 * b2L + wL * 1.0526913
            let pinkL = (b0L + b1L + b2L + wL * 0.1848) * 0.085
            lpL += 0.22 * (pinkL - lpL)

            b0R = 0.99765 * b0R + wR * 0.0990460
            b1R = 0.96300 * b1R + wR * 0.2965164
            b2R = 0.57000 * b2R + wR * 1.0526913
            let pinkR = (b0R + b1R + b2R + wR * 0.1848) * 0.085
            lpR += 0.22 * (pinkR - lpR)

            // Gentle slow rain intensity swell (periodic over loop duration)
            let swell = 0.88 + 0.12 * sin(2.0 * .pi * t / duration)
            // Blend warm low-passed body with airy fine drizzle
            left[i] = (lpL * 0.72 + pinkL * 0.28) * swell
            right[i] = (lpR * 0.72 + pinkR * 0.28) * swell
        }

        // Scatter subtle soft water-droplet taps on window glass
        let dropCount = Int(duration * 14)
        for _ in 0..<dropCount {
            let start = Int(abs(randSigned()) * Double(totalGen - 900))
            let freq = 620.0 + abs(randSigned()) * 1150.0
            let pan = (randSigned() + 1.0) * 0.5
            let amp = 0.025 + abs(randSigned()) * 0.035
            let decay = 0.012 + abs(randSigned()) * 0.016
            let len = min(totalGen - start, Int(decay * 5.0 * Double(sampleRate)))
            for k in 0..<len {
                let dt = Double(k) / Double(sampleRate)
                let env = exp(-dt / decay) * min(1.0, dt / 0.0012)
                let s = sin(2.0 * .pi * freq * dt) * env * amp
                left[start + k] += s * (1.0 - pan * 0.65)
                right[start + k] += s * (0.35 + pan * 0.65)
            }
        }

        // Equal-power crossfade tail into head for a 100% seamless loop
        for i in 0..<fadeSamples {
            let u = Double(i) / Double(fadeSamples)
            let fadeIn = sin(u * .pi * 0.5)
            let fadeOut = cos(u * .pi * 0.5)
            left[i] = left[i] * fadeIn + left[loopSamples + i] * fadeOut
            right[i] = right[i] * fadeIn + right[loopSamples + i] * fadeOut
        }

        // Pack 16-bit stereo WAV
        let dataBytes = loopSamples * 4
        var wav = Data(capacity: 44 + dataBytes)
        func append<T: FixedWidthInteger>(_ v: T) {
            withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + dataBytes))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))            // PCM
        append(UInt16(2))            // stereo
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 4))
        append(UInt16(4))
        append(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        append(UInt32(dataBytes))
        for i in 0..<loopSamples {
            let l = max(-1.0, min(1.0, left[i]))
            let r = max(-1.0, min(1.0, right[i]))
            append(Int16(l * Double(Int16.max)))
            append(Int16(r * Double(Int16.max)))
        }
        return wav
    }
}
