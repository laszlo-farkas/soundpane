import AppKit
import SwiftUI

enum UsageLicenseText {
    static let title = "Terms of Use and Hearing Safety"

    struct Section: Identifiable {
        var id: String { title }
        let title: String
        let body: String
    }

    static let sections: [Section] = [
        Section(
            title: "Overview",
            body: """
            Soundpane lets you adjust per-app volume and, for pinned applications, increase gain above 100% (up to 200% of the original level).
            """
        ),
        Section(
            title: "Hearing and equipment risk",
            body: """
            Levels above 100% can be noticeably louder than the app's normal output. Sustained or sudden high levels may cause permanent hearing loss, tinnitus, pain, or discomfort. They may also cause clipping, distortion, or damage to headphones, speakers, or other equipment. You are responsible for setting safe levels, taking breaks, and stopping use if you experience any adverse effects.
            """
        ),
        Section(
            title: "No professional advice",
            body: """
            Soundpane is a convenience tool, not medical, occupational-health, or safety equipment. It does not measure sound pressure level and cannot tell you what is safe for your ears or environment.
            """
        ),
        Section(
            title: "Your responsibility",
            body: """
            You agree to use Soundpane only on your own informed judgment and at your own risk. You will not use boosted gain in situations where louder audio could endanger you or others (for example while driving or operating machinery).
            """
        ),
        Section(
            title: "Limitation of liability",
            body: """
            To the fullest extent permitted by applicable law, the developer of Soundpane disclaims all liability for any injury, hearing loss, property damage, data loss, or other harm arising from your use of the app, including use of per-app boost above 100%, whether or not caused by malfunction of the software. The app is provided \"as is\" without warranty of any kind.
            """
        ),
        Section(
            title: "Acceptance",
            body: """
            By choosing \"I Agree,\" you confirm that you have read and understood these terms and agree to be bound by them. If you do not agree, choose \"Quit\" and do not use Soundpane.
            """
        ),
    ]
}

struct UsageLicensePanel: View {
    var isRequired: Bool
    var onAccept: () -> Void
    var onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(UsageLicenseText.title)
                    .font(.title2.weight(.semibold))
                Text("Required once before using Soundpane, including volume boost above 100%.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(UsageLicenseText.sections) { section in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.title)
                                .font(.body.weight(.semibold))
                            Text(section.body)
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
            }
            .frame(minHeight: 240, maxHeight: 320)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.35)))
            .textSelection(.enabled)

            HStack {
                if isRequired {
                    Button("Quit") { onDecline() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Spacer(minLength: 0)
                    Button("Close") { onDecline() }
                        .keyboardShortcut(.cancelAction)
                }
                Spacer(minLength: 0)
                if isRequired {
                    Button("I Agree") { onAccept() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

@MainActor
final class UsageLicenseWindowController: NSObject, NSWindowDelegate {
    static let shared = UsageLicenseWindowController()

    private var window: NSWindow?
    private var mode: Mode = .required

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    private enum Mode {
        case required
        case review
    }

    func presentRequiredIfNeeded() {
        guard !UsageLicenseGate.isAccepted else { return }
        present(mode: .required)
    }

    func presentRequired() {
        present(mode: .required)
    }

    func presentForReview() {
        present(mode: .review)
    }

    private func present(mode: Mode) {
        self.mode = mode
        NotificationCenter.default.post(name: .soundpaneCloseMenuPopover, object: nil)

        if let window {
            rebuildContent(in: window, mode: mode)
            showExistingWindow(window)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.createAndShowWindow(mode: mode)
        }
    }

    private func showExistingWindow(_ window: NSWindow) {
        AppWindowPresentation.centerOnActiveScreen(window)
        AppWindowPresentation.presentKeyWindow(window)
    }

    private func createAndShowWindow(mode: Mode) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 480),
            styleMask: mode == .required ? [.titled, .fullSizeContentView] : [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Soundpane"
        window.contentMinSize = NSSize(width: 480, height: 400)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.delegate = self
        rebuildContent(in: window, mode: mode)
        self.window = window
        showExistingWindow(window)
    }

    private func rebuildContent(in window: NSWindow, mode: Mode) {
        let required = mode == .required
        let hosting = NSHostingController(
            rootView: UsageLicensePanel(
                isRequired: required,
                onAccept: { [weak self] in self?.acceptAndClose() },
                onDecline: { [weak self] in self?.decline(fromRequired: required) }
            )
        )
        hosting.sizingOptions = [.intrinsicContentSize]
        window.contentViewController = hosting
    }

    private func acceptAndClose() {
        UsageLicenseGate.accept()
        closeWindow(restoreAccessory: true)
    }

    private func decline(fromRequired: Bool) {
        if fromRequired {
            NSApp.terminate(nil)
        } else {
            closeWindow(restoreAccessory: true)
        }
    }

    private func closeWindow(restoreAccessory: Bool) {
        window?.orderOut(nil)
        if restoreAccessory {
            DispatchQueue.main.async {
                AppWindowPresentation.restoreAccessoryIfIdle()
            }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        switch mode {
        case .required:
            NSApp.terminate(nil)
            return false
        case .review:
            closeWindow(restoreAccessory: true)
            return true
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow,
              closingWindow === window else { return }
        window = nil
        DispatchQueue.main.async {
            AppWindowPresentation.restoreAccessoryIfIdle()
        }
    }
}
