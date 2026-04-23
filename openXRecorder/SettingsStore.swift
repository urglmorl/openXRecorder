import Foundation

@MainActor
final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private let outputFolderKey = "OutputFolderPath"
    private let voiceIsolationKey = "NoiseReductionEnabled"

    var outputFolderURL: URL {
        if let path = defaults.string(forKey: outputFolderKey), !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return defaultOutputFolder
    }

    var defaultOutputFolder: URL {
        let movies = (try? FileManager.default.url(
            for: .moviesDirectory, in: .userDomainMask, appropriateFor: nil, create: false
        )) ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Movies")
        return movies.appendingPathComponent("openXRecorder", isDirectory: true)
    }

    var isOutputFolderCustom: Bool {
        outputFolderURL.standardizedFileURL.path != defaultOutputFolder.standardizedFileURL.path
    }

    var outputFolderDisplayName: String {
        (outputFolderURL.path as NSString).abbreviatingWithTildeInPath
    }

    func setOutputFolder(_ url: URL) {
        defaults.set(url.path, forKey: outputFolderKey)
    }

    func resetOutputFolder() {
        defaults.removeObject(forKey: outputFolderKey)
    }

    // Default: on. When the key has never been written, treat as enabled.
    var noiseReductionEnabled: Bool {
        if defaults.object(forKey: voiceIsolationKey) == nil { return true }
        return defaults.bool(forKey: voiceIsolationKey)
    }

    func setNoiseReduction(_ enabled: Bool) {
        defaults.set(enabled, forKey: voiceIsolationKey)
    }
}
