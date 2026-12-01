import AppKit
import Foundation

struct ReleaseUpdateOffer: Equatable, Sendable {
    var tagName: String
    var version: String
    var releasePageURL: URL
    var archiveURL: URL
    var checksumURL: URL
    var archiveName: String
    var releaseNotes: String?
}

private struct GitHubLatestRelease: Decodable {
    var tag_name: String
    var html_url: String
    var body: String?
    var assets: [GitHubReleaseAsset]
}

private struct GitHubReleaseAsset: Decodable {
    var name: String
    var browser_download_url: String
}

enum GitHubReleaseUpdate {
    static let repository = "laszlo-farkas/soundpane"
    static let releaseAssetSuffix = "-Release.zip"

    enum CheckError: Error {
        case badResponse
        case missingAsset
        case decodeFailed
    }

    static func checkForUpdate(installedVersion: String) async throws -> ReleaseUpdateOffer? {
        let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Soundpane", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 18

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              response.url?.scheme == "https", response.url?.host == "api.github.com",
              data.count <= 65_536 else {
            throw CheckError.badResponse
        }

        let payload = try JSONDecoder().decode(GitHubLatestRelease.self, from: data)
        let version = normalizeTag(payload.tag_name)
        guard version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil,
              let page = URL(string: payload.html_url), page.scheme == "https", page.host == "github.com" else {
            throw CheckError.decodeFailed
        }
        guard VersionCompare.isNewer(version, than: installedVersion) else { return nil }

        guard let archive = payload.assets.first(where: { $0.name == "Soundpane-\(version)\(releaseAssetSuffix)" }),
              let checksum = payload.assets.first(where: { $0.name == "\(archive.name).sha256" }),
              let archiveURL = URL(string: archive.browser_download_url), isReleaseURL(archiveURL),
              let checksumURL = URL(string: checksum.browser_download_url), isReleaseURL(checksumURL) else {
            throw CheckError.missingAsset
        }

        return ReleaseUpdateOffer(
            tagName: payload.tag_name,
            version: version,
            releasePageURL: page,
            archiveURL: archiveURL,
            checksumURL: checksumURL,
            archiveName: archive.name,
            releaseNotes: payload.body?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        )
    }

    static func normalizeTag(_ tag: String) -> String {
        tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    private static func isReleaseURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" &&
            ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host?.lowercased() ?? "")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

@MainActor
final class UpdateCoordinator: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case installing
        case upToDate
        case available(ReleaseUpdateOffer)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle

    private static let automaticCheckKey = "com.laszlo-farkas.soundpane.checkUpdatesAutomatically"
    private let defaults: UserDefaults
    @Published var checksAutomatically: Bool {
        didSet { defaults.set(checksAutomatically, forKey: Self.automaticCheckKey) }
    }

    private let dismissedKey = "com.laszlo-farkas.soundpane.dismissedUpdateTag"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.checksAutomatically = defaults.object(forKey: Self.automaticCheckKey) as? Bool ?? true
    }

    func checkForUpdates(userInitiated: Bool) {
        guard status != .checking && status != .installing else { return }
        #if DEBUG
        if !userInitiated {
            status = .idle
            return
        }
        #endif
        status = .checking
        let installed = BuildInfo.marketingVersion
        Task {
            do {
                if let offer = try await GitHubReleaseUpdate.checkForUpdate(installedVersion: installed) {
                    status = .available(offer)
                    if userInitiated { return }
                    promptIfNeeded(offer)
                } else {
                    status = .upToDate
                }
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    func install() {
        guard case let .available(offer) = status else { return }
        status = .installing
        Task {
            do {
                try await UpdateInstaller.install(offer)
                NSApp.terminate(nil)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    func openReleasePage(for offer: ReleaseUpdateOffer) {
        NSWorkspace.shared.open(offer.releasePageURL)
    }

    func dismiss(_ offer: ReleaseUpdateOffer) {
        defaults.set(offer.tagName, forKey: dismissedKey)
        if case .available = status { status = .upToDate }
    }

    private func promptIfNeeded(_ offer: ReleaseUpdateOffer) {
        guard defaults.string(forKey: dismissedKey) != offer.tagName,
              UsageLicenseGate.isAccepted else { return }
        let alert = NSAlert()
        alert.messageText = "Soundpane \(offer.version) is available"
        alert.informativeText = offer.releaseNotes ?? "Download and install the verified update now."
        alert.addButton(withTitle: "Install Update")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            install()
        case .alertThirdButtonReturn:
            dismiss(offer)
        default:
            break
        }
    }

    func checkOnLaunchIfNeeded() {
        guard checksAutomatically else { return }
        checkForUpdates(userInitiated: false)
    }
}
