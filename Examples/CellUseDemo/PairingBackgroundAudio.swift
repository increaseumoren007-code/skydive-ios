import AVFoundation
import Foundation

/// Keeps the pairing protocol alive while iPadOS Settings is foregrounded.
///
/// This is scoped to an explicit pairing attempt. The silent playback session
/// uses mixWithOthers so it does not take over audio from other applications.
@MainActor
final class PairingBackgroundAudio {
    private struct PreviousSession {
        let category: AVAudioSession.Category
        let mode: AVAudioSession.Mode
        let options: AVAudioSession.CategoryOptions
    }

    private let session = AVAudioSession.sharedInstance()
    private var player: AVAudioPlayer?
    private var previousSession: PreviousSession?

    var isActive: Bool {
        player?.isPlaying == true
    }

    func start() throws {
        guard player == nil else { return }

        let previous = PreviousSession(
            category: session.category,
            mode: session.mode,
            options: session.categoryOptions
        )

        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let candidate = try AVAudioPlayer(data: Self.silentWaveform())
            candidate.numberOfLoops = -1
            candidate.volume = 0

            guard candidate.prepareToPlay(), candidate.play() else {
                throw PairingBackgroundAudioError.playbackCouldNotStart
            }

            player = candidate
            previousSession = previous
        } catch {
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            try? session.setCategory(
                previous.category,
                mode: previous.mode,
                options: previous.options
            )
            throw error
        }
    }

    func stop() {
        player?.stop()
        player = nil

        guard let previousSession else { return }
        self.previousSession = nil

        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
        try? session.setCategory(
            previousSession.category,
            mode: previousSession.mode,
            options: previousSession.options
        )
    }

    /// One second of mono, 44.1 kHz, 16-bit PCM silence in a standard WAV file.
    private static func silentWaveform() -> Data {
        let sampleRate: UInt32 = 44_100
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let blockAlign = channels * (bitsPerSample / 8)
        let byteRate = sampleRate * UInt32(blockAlign)
        let pcm = Data(repeating: 0, count: Int(sampleRate) * Int(blockAlign))

        var wave = Data("RIFF".utf8)
        appendLittleEndian(UInt32(36 + pcm.count), to: &wave)
        wave.append(contentsOf: Data("WAVEfmt ".utf8))
        appendLittleEndian(UInt32(16), to: &wave)
        appendLittleEndian(UInt16(1), to: &wave) // Linear PCM
        appendLittleEndian(channels, to: &wave)
        appendLittleEndian(sampleRate, to: &wave)
        appendLittleEndian(byteRate, to: &wave)
        appendLittleEndian(blockAlign, to: &wave)
        appendLittleEndian(bitsPerSample, to: &wave)
        wave.append(contentsOf: Data("data".utf8))
        appendLittleEndian(UInt32(pcm.count), to: &wave)
        wave.append(pcm)
        return wave
    }

    private static func appendLittleEndian<Value: FixedWidthInteger>(
        _ value: Value,
        to data: inout Data
    ) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { bytes in
            data.append(contentsOf: bytes)
        }
    }
}

private enum PairingBackgroundAudioError: Error {
    case playbackCouldNotStart
}
