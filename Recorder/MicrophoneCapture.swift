import AVFoundation
import CoreMedia

protocol MicrophoneCaptureDelegate: AnyObject {
    func microphoneCapture(_ capture: MicrophoneCapture, didOutput buffer: CMSampleBuffer)
}

final class MicrophoneCapture: NSObject, @unchecked Sendable {
    nonisolated(unsafe) weak var delegate: (any MicrophoneCaptureDelegate)?

    private let session = AVCaptureSession()
    private let output  = AVCaptureAudioDataOutput()
    private let queue   = DispatchQueue(label: "recorder.mic", qos: .userInteractive)

    enum MicrophoneError: Error, LocalizedError {
        case noMicrophone
        case cannotAddInput
        case cannotAddOutput

        var errorDescription: String? {
            switch self {
            case .noMicrophone:    return "No microphone device was found."
            case .cannotAddInput:  return "Cannot attach the microphone input to the capture session."
            case .cannotAddOutput: return "Cannot attach the audio output to the capture session."
            }
        }
    }

    override init() { super.init() }

    func start() throws {
        guard !session.isRunning else { return }

        session.beginConfiguration()

        for i in session.inputs  { session.removeInput(i) }
        for o in session.outputs { session.removeOutput(o) }

        guard let device = AVCaptureDevice.default(for: .audio) else {
            session.commitConfiguration()
            throw MicrophoneError.noMicrophone
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw MicrophoneError.cannotAddInput
        }
        session.addInput(input)

        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw MicrophoneError.cannotAddOutput
        }
        session.addOutput(output)

        session.commitConfiguration()
        session.startRunning()
    }

    func stop() {
        guard session.isRunning else { return }
        session.stopRunning()
    }
}

extension MicrophoneCapture: AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        delegate?.microphoneCapture(self, didOutput: sampleBuffer)
    }
}
