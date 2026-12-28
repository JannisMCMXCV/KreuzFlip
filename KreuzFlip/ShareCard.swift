import SwiftUI
import UIKit

/// Shares the result as a picture. It never shows the puzzle.
struct ShareButton: View {
    let title: String
    let size: Int
    let game: Game
    let theme: Theme
    @State private var card: Image?

    var body: some View {
        Group {
            if let card {
                ShareLink(item: card, preview: SharePreview("Kreuz-Flip · " + title, image: card)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .frame(width: 64, height: 64)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Share result")
            }
        }
        .frame(minWidth: 64, minHeight: 64)
        .task(id: title) { card = render() }
    }

    private func render() -> Image? {
        let renderer = ImageRenderer(content: ShareCard(title: title, size: size, game: game))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

private struct ShareCard: View {
    let title: String
    let size: Int
    let game: Game

    var body: some View {
        VStack(spacing: 18) {
            // The app icon's idea: four glass tiles.
            VStack(spacing: 6) {
                HStack(spacing: 6) { tile(true); tile(false) }
                HStack(spacing: 6) { tile(false); tile(true) }
            }
            VStack(spacing: 4) {
                Text("Kreuz-Flip").font(.system(size: 30, weight: .bold))
                Text(title).font(.system(size: 15)).foregroundStyle(Color(hex: 0xa5a5ab))
            }
            HStack(spacing: 26) {
                value("\(size)×\(size)", "Size")
                value("\(game.moves)", "Moves")
                value("\(game.used)", "✚")
                value(formatTime(game.seconds), "Time")
            }
        }
        .foregroundStyle(Color(hex: 0xececee))
        .padding(32)
        .frame(width: 360, height: 360)
        .background(Color(hex: 0x222225))
    }

    private func tile(_ black: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color(hex: black ? 0x0b0b0d : 0xf7f6f3))
            .strokeBorder(.white.opacity(0.25), lineWidth: 1)
            .frame(width: 44, height: 44)
    }

    private func value(_ text: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(text).font(.system(size: 24, weight: .semibold)).monospacedDigit()
            Text(label).font(.system(size: 12)).foregroundStyle(Color(hex: 0xa5a5ab))
        }
    }
}
