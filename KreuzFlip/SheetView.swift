import SwiftUI

struct SheetView: View {
    let store: GameStore
    let theme: Theme
    @State private var mute = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.38).ignoresSafeArea()
            VStack(spacing: 14) {
                content
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 20)
            .frame(maxWidth: 420)
            .background(theme.sheet, in: RoundedRectangle(cornerRadius: 36))
            .overlay(RoundedRectangle(cornerRadius: 36).strokeBorder(theme.edge))
            .padding(10)
        }
    }

    @ViewBuilder private var content: some View {
        switch store.sheet {
        case .buy:
            Text("✚ 100").font(.system(size: 52, weight: .light))
            Text("Cross flips for every level.\nThey never expire.").foregroundStyle(theme.secondary)
            mainButton("Get for €0.99") { store.buy() }
            plainButton("Cancel") { store.sheet = nil }
            Text("Prototype: nothing is charged.").font(.footnote).foregroundStyle(theme.secondary)
        case .ad:
            Text("No free cross flips").font(.title3.weight(.semibold))
            Text("Watch a short ad and keep playing this level?").foregroundStyle(theme.secondary)
            mainButton("Watch ad · ✚ 2") { store.watchAd() }
            Button {
                store.sheet = .buy
            } label: {
                Text("Get 100 ✚ · €0.99")
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .soft(theme, Capsule())
            }
            .buttonStyle(.plain)
            plainButton("No, thanks") { store.declineAd(mute: mute) }
            if store.data.declinedAd {
                Toggle("Don’t ask for 3 hours", isOn: $mute)
                    .foregroundStyle(theme.secondary)
            }
        default:
            VStack(spacing: 6) {
                Text("Ad playing")
                Text("(placeholder)").font(.footnote).foregroundStyle(theme.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
        }
    }

    private func mainButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .foregroundStyle(theme.background)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(theme.text, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func plainButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
