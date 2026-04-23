import AVFoundation
import CoreMedia
import Darwin

protocol MicrophoneCaptureDelegate: AnyObject {
    func microphoneCapture(_ capture: MicrophoneCapture, didOutput buffer: CMSampleBuffer)
}

/// Microphone capture built on `AVAudioEngine`.
///
/// When `voiceProcessingEnabled` is true, the input node runs through
/// Apple's Voice Processing I/O unit (`kAudioUnitSubType_VoiceProcessingIO`).
/// That unit handles noise suppression, echo cancellation, and automatic
/// gain control — the same pipeline FaceTime uses. When silent, VPIO
/// outputs near-zero samples; when speaking, it outputs cleaned voice.
///
/// The tap block delivers `AVAudioPCMBuffer`s on the audio render thread.
/// We convert each to a `CMSampleBuffer` with a host-clock presentation
/// timestamp (matching what ScreenCaptureKit produces for video), so the
/// `AVAssetWriter` microphone track lines up with the rest of the file.
final class MicrophoneCapture: NSObject, @unchecked Sendable {
    nonisolated(unsafe) weak var delegate: (any MicrophoneCaptureDelegate)?

    private let engine = AVAudioEngine()
    private var isRunning = false

    /// Whether Apple's Voice Processing I/O (noise suppression + AGC +
    /// echo cancellation) is applied. Read once at `start()`.
    var voiceProcessingEnabled = true

    enum MicrophoneError: Error, LocalizedError {
        case engineStartFailed(Error)
        case voiceProcessingFailed(Error)

        var errorDescription: String? {
            switch self {
            case .engineStartFailed(let e):
                return "Microphone engine failed to start: \(e.localizedDescription)"
            case .voiceProcessingFailed(let e):
                return "Voice processing setup failed: \(e.localizedDescription)"
            }
        }
    }

    override init() { super.init() }

    func start() throws {
        guard !isRunning else { return }

        let input = engine.inputNode

        // Voice processing must be toggled before the first tap / start.
        // setVoiceProcessingEnabled(false) fails if VPIO was never enabled,
        // so we try-enable and swallow the disable-failure case.
        if voiceProcessingEnabled {
            do {
                try input.setVoiceProcessingEnabled(true)
            } catch {
                throw MicrophoneError.voiceProcessingFailed(error)
            }
        } else {
            try? input.setVoiceProcessingEnabled(false)
        }

        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, time in
            self?.forward(buffer: buffer, time: time)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw MicrophoneError.engineStartFailed(error)
        }
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
    }

    // MARK: - Tap handler

    private func forward(buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        guard let sampleBuffer = Self.makeSampleBuffer(from: buffer, time: time) else { return }
        delegate?.microphoneCapture(self, didOutput: sampleBuffer)
    }

    private static func makeSampleBuffer(from pcm: AVAudioPCMBuffer, time: AVAudioTime) -> CMSampleBuffer? {
        // Format description from the PCM format.
        var formatDesc: CMAudioFormatDescription?
        let fmtStatus = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: pcm.format.streamDescription,
            layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        )
        guard fmtStatus == noErr, let formatDesc else { return nil }

        // Host-clock PTS (mach_absolute_time → nanoseconds → CMTime).
        let pts = hostTimeToCMTime(time.hostTime)

        var sampleBuffer: CMSampleBuffer?
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: Int32(pcm.format.sampleRate)),
            presentationTimeStamp: pts,
            decodeTimeStamp: .invalid
        )
        let sbStatus = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault,
            dataBuffer: nil,
            dataReady: false,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDesc,
            sampleCount: CMItemCount(pcm.frameLength),
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard sbStatus == noErr, let sampleBuffer else { return nil }

        // Attach the raw PCM data. The API copies, so reusing `pcm` after is safe.
        let dataStatus = CMSampleBufferSetDataBufferFromAudioBufferList(
            sampleBuffer,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0,
            bufferList: pcm.audioBufferList
        )
        guard dataStatus == noErr else { return nil }

        return sampleBuffer
    }

    private static func hostTimeToCMTime(_ hostTime: UInt64) -> CMTime {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let nanos = hostTime &* UInt64(timebase.numer) / UInt64(timebase.denom)
        return CMTime(value: CMTimeValue(nanos), timescale: 1_000_000_000)
    }
}
