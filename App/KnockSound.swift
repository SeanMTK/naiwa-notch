import AppKit

/// Two short glass taps with the same partials and envelope as the reviewed preview.
@MainActor final class KnockSound {
    private let sounds = (0...1).map { NSSound(data: wav($0)) }

    func play(_ index: Int) { sounds[index]?.play() }
    func stop() { for sound in sounds { sound?.stop() } }

    static func wav(_ index: Int) -> Data {
        let sampleRate = 48000
        let samples = Int(0.108 * Double(sampleRate))
        let pitch = index == 0 ? 1.0 : 1.1
        let tones = [
            (390.0, 0.18, 0.082), (1060.0, 0.09, 0.069),
            (2380.0, 0.06, 0.040), (3470.0, 0.035, 0.088),
        ]
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + samples * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))  // PCM
        append(UInt16(1))  // mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(UInt32(samples * 2))
        for i in 0..<samples {
            let t = Double(i) / Double(sampleRate)
            var value = 0.0
            for (hz, weight, decay) in tones where t < decay + 0.02 {
                let envelope = t < 0.002 ? t / 0.002 : max(0, (decay - t) / (decay - 0.002))
                let gain = 0.0001 * pow(weight / 0.0001, envelope)
                value += gain * sin(2 * .pi * hz * pitch * t)
            }
            append(Int16(value * Double(Int16.max)))
        }
        return data
    }
}
