import AppKit
import Foundation

enum SupportLinks {
    private static let handle = "laszlofarkas78"
    private static let coffeeAmount = "5"
    private static let beerAmount = "8"

    private static func url(amount: String) -> URL {
        URL(string: "https://paypal.me/\(handle)/\(amount)")!
    }

    static func openBuyCoffee() {
        NSWorkspace.shared.open(url(amount: coffeeAmount))
    }

    static func openBuyBeer() {
        NSWorkspace.shared.open(url(amount: beerAmount))
    }
}