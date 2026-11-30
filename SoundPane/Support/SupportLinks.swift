import AppKit
import Foundation

enum SupportLinks {
    private static let handle = "laszlofarkas78"
    private static let coffeeAmount = "5HUF"
    private static let beerAmount = "8HUF"

    private static func url(amount: String) -> URL {
        URL(string: "https://paypal.me/\(handle)/\(amount)")!
    }

    static let coffeeURL = url(amount: coffeeAmount)
    static let beerURL = url(amount: beerAmount)

    static func openBuyCoffee() {
        openInBrowser(coffeeURL)
    }

    static func openBuyBeer() {
        openInBrowser(beerURL)
    }

    /// Default browser, frontmost window (new tab when the browser supports it, not a separate app window).
    private static func openInBrowser(_ url: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(url, configuration: config)
    }
}