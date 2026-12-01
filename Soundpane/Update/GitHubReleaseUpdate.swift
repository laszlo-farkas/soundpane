import AppKit
import Foundation

struct ReleaseUpdateOffer: Equatable, Sendable {
    var tagName: String
    var version: String
    var releasePageURL: URL
    var downloadURL: URL
    var releaseNotes: String?
}

enum GitHubReleaseUpdate {
    static let repository = "laszlo-farkas/soundpane"
    static let releaseAssetPattern = "Soundpane"
    static let releaseAssetSuffix = "Release.zip"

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

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw CheckError.badResponse
        }

        let payload = try JSONDecoder().decode(GitHubLatestRelease.self, from: data)
        let version = normalizeTag(payload.tag_name)
        guard VersionCompare.isNewer(version, than: installedVersion) else { return nil }

        guard let asset = payload.assets.first(where: { matchesReleaseAsset($0.name) }),
              let download = URL(string: asset.browser_download_url) else {
            throw CheckError.missingAsset
        }

        let page = URL(string: payload.html_url) ?? url
        return ReleaseUpdateOffer(
            tagName: payload.tag_name,
            version: version,
            releasePageURL: page,
            downloadURL: download,
            releaseNotes: payload.body?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        )
    }

    static func normalizeTag(_ tag: String) -> String {
        tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    static func matchesReleaseAsset(_ name: String) -> Bool {
        guard name.hasSuffix(releaseAssetSuffix) else { return false }
        return name.contains(releaseAssetPattern) || name.contains("SoundPane")
    }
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

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

@MainActor
final class UpdateCoordinator: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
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
                    await MainActor.run {
                        self.status = .available(offer)
                        self.promptIfNeeded(offer)
                    }
                } else {
                    await MainActor.run { self.status = .upToDate }
                }
            } catch {
                await MainActor.run {
                    self.status = .failed(error.localizedDescription)
                }
            }
        }
    }

    func openDownload(for offer: ReleaseUpdateOffer) {
        NSWorkspace.shared.open(offer.downloadURL)
    }

    func openReleasePage(for offer: ReleaseUpdateOffer) {
        NSWorkspace.shared.open(offer.releasePageURL)
    }

    func dismiss(_ offer: ReleaseUpdateOffer) {
        UserDefaults.standard.set(offer.tagName, forKey: dismissedKey)
        if case .available = status {
            status = .upToDate
        }
    }

    private func promptIfNeeded(_ offer: ReleaseUpdateOffer) {
        let dismissed = UserDefaults.standard.string(forKey: dismissedKey)
        guard dismissed != offer.tagName else { return }
        guard UsageLicenseGate.isAccepted else { return }
        let alert = NSAlert()
        alert.messageText = "Soundpane \(offer.version) is available"
        alert.informativeText = offer.releaseNotes ?? "Download the new build from GitHub Releases, then replace Soundpane in Applications."
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            openDownload(for: offer)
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
