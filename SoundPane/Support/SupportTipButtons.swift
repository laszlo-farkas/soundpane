import SwiftUI

enum SupportTipButtons {
    static let coffeeOrange = Color(red: 1.0, green: 0.518, blue: 0.106)
    static let beerAmber = Color(red: 0.831, green: 0.557, blue: 0.153)

    struct Coffee: View {
        var body: some View {
            Button {
                SupportLinks.openBuyCoffee()
            } label: {
                label(icon: "cup.and.saucer.fill", title: "Buy me a coffee")
            }
            .buttonStyle(SupportTipButtonStyle(background: coffeeOrange))
            .accessibilityLabel("Buy me a coffee on PayPal")
        }
    }

    struct Beer: View {
        var body: some View {
            Button {
                SupportLinks.openBuyBeer()
            } label: {
                label(icon: "mug.fill", title: "Buy me a beer")
            }
            .buttonStyle(SupportTipButtonStyle(background: beerAmber))
            .accessibilityLabel("Buy me a beer on PayPal")
        }
    }

    private static func label(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
            Text(title)
                .font(.body.weight(.semibold))
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right")
                .font(.caption.weight(.bold))
                .opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SupportTipButtonStyle: ButtonStyle {
    let background: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(background.opacity(configuration.isPressed ? 0.82 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: background.opacity(0.35), radius: configuration.isPressed ? 2 : 4, y: 2)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}