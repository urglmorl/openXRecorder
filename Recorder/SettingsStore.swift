import Foundation

@MainActor
final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private let outputFolderKey = "OutputFolderPath"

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
        return movies.appendingPathComponent("Recorder", isDirectory: true)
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
}
