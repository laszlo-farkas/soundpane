import CryptoKit
import Foundation

enum UpdateInstaller {
    private static let bundleIdentifier = "com.laszlo-farkas.soundpane"
    private static let developerTeam = "CNC5873L5X"
    private static let maximumArchiveSize: Int64 = 512 * 1_024 * 1_024

    enum Failure: LocalizedError {
        case invalidChecksum
        case invalidDownload
        case invalidApplication
        case signatureRejected
        case installLocationUnavailable
        case stagingFailed

        var errorDescription: String? {
            switch self {
            case .invalidChecksum: "The downloaded update checksum is missing or invalid."
            case .invalidDownload: "The downloaded update is incomplete or too large."
            case .invalidApplication: "The update does not contain a compatible Soundpane app."
            case .signatureRejected: "The update is not signed by the expected Apple Developer."
            case .installLocationUnavailable: "Soundpane is not in a writable Applications folder. Move it to Applications and try again."
            case .stagingFailed: "The update helper is missing or could not be started."
            }
        }
    }

    static func install(_ release: ReleaseUpdateOffer) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        configuration.httpAdditionalHeaders = [
            "Accept": "application/octet-stream",
            "User-Agent": "Soundpane-Updater"
        ]
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("SoundpaneUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        var keepWork = false
        defer { if !keepWork { try? FileManager.default.removeItem(at: work) } }

        let (checksumData, checksumResponse) = try await session.data(from: release.checksumURL)
        guard valid(checksumResponse), checksumData.count <= 4_096,
              let checksumText = String(data: checksumData, encoding: .utf8) else {
            throw Failure.invalidChecksum
        }
        let fields = checksumText.split(whereSeparator: \.isWhitespace)
        guard let expectedHash = fields.first.map(String.init),
              expectedHash.range(of: #"^[a-fA-F0-9]{64}$"#, options: .regularExpression) != nil,
              fields.count == 1 || fields[1].trimmingCharacters(in: CharacterSet(charactersIn: "*")) == release.archiveName else {
            throw Failure.invalidChecksum
        }

        let (download, downloadResponse) = try await session.download(from: release.archiveURL)
        guard valid(downloadResponse),
              let size = (try? FileManager.default.attributesOfItem(atPath: download.path)[.size]) as? NSNumber,
              size.int64Value > 0, size.int64Value <= maximumArchiveSize else {
            throw Failure.invalidDownload
        }
        let archive = work.appendingPathComponent(release.archiveName)
        try FileManager.default.moveItem(at: download, to: archive)
        let digest = SHA256.hash(data: try Data(contentsOf: archive, options: .mappedIfSafe))
            .map { String(format: "%02x", $0) }.joined()
        guard digest.caseInsensitiveCompare(expectedHash) == .orderedSame else { throw Failure.invalidChecksum }

        let extracted = work.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", archive.path, extracted.path])
        let candidate = extracted.appendingPathComponent("Soundpane.app", isDirectory: true)
        try validate(candidate, version: release.version)

        let target = Bundle.main.bundleURL.standardizedFileURL
        let parent = target.deletingLastPathComponent()
        guard target.lastPathComponent == "Soundpane.app",
              ["Applications", "Applications.localized"].contains(parent.lastPathComponent),
              FileManager.default.isWritableFile(atPath: parent.path) else {
            throw Failure.installLocationUnavailable
        }
        let staged = parent.appendingPathComponent(".Soundpane.update-\(UUID().uuidString).app", isDirectory: true)
        try FileManager.default.copyItem(at: candidate, to: staged)
        do {
            try validate(staged, version: release.version)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }

        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/SoundpaneUpdater.sh")
        guard FileManager.default.isReadableFile(atPath: helper.path) else {
            try? FileManager.default.removeItem(at: staged)
            throw Failure.stagingFailed
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [helper.path, "--parent-pid", String(ProcessInfo.processInfo.processIdentifier),
                             "--target", target.path, "--staged", staged.path,
                             "--cleanup", work.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            keepWork = true
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw Failure.stagingFailed
        }
    }

    private static func valid(_ response: URLResponse) -> Bool {
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode),
              let url = response.url, url.scheme?.lowercased() == "https" else { return false }
        return ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
            .contains(url.host?.lowercased() ?? "")
    }

    private static func validate(_ app: URL, version: String) throws {
        guard let bundle = Bundle(url: app),
              bundle.bundleIdentifier == bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
              FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/Soundpane").path) else {
            throw Failure.invalidApplication
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path], error: .signatureRejected)
        let details = try run("/usr/bin/codesign", ["--display", "--verbose=4", app.path], capture: true)
        guard details.contains("TeamIdentifier=\(developerTeam)") else { throw Failure.signatureRejected }
    }

    @discardableResult
    private static func run(_ path: String, _ arguments: [String], capture: Bool = false,
                            error: Failure = .invalidApplication) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = capture ? pipe : FileHandle.nullDevice
        process.standardError = capture ? pipe : FileHandle.nullDevice
        try process.run()
        let output = capture ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw error }
        return String(data: output, encoding: .utf8) ?? ""
    }
}
