import SwiftUI

struct ContentView: View {
    @State private var store = GameStore()
    @State private var boardRect = CGRect.zero
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase

    private var theme: Theme {
        Theme.all[store.data.theme ?? (systemScheme == .dark ? 1 : 0)]
    }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            BoardView(store: store, boardID: store.boardID, rect: boardRect, theme: theme.index,
                      active: !store.paused && store.sheet == nil)
                .ignoresSafeArea()
            GeometryReader { geo in
                playScreen(geo.size)
            }
            if store.sheet != nil { SheetView(store: store, theme: theme) }
            if store.paused { PauseView(store: store, theme: theme) }
        }
        .foregroundStyle(theme.text)
        .preferredColorScheme(store.data.theme == nil ? nil : (theme.isDark ? .dark : .light))
        .task {
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                let now = Date()
                store.tick(min(1, now.timeIntervalSince(last)))
                last = now
            }
        }
        .task { GameCenter.shared.start { store.syncScores() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                store.paused = true
                store.save()
            } else if phase == .active {
                store.refreshDaily()
            }
        }
    }

    /// Float over the middle of the board once solved, in the system's glass.
    private var solvedButtons: some View {
        let show = !store.isFidget && store.game.done
        return ZStack {
            if show {
                HStack(spacing: 18) {
                    ShareButton(title: store.resultTitle, size: store.size, game: store.game, theme: theme)
                    if store.mode != .daily {
                        Button {
                            store.next()
                        } label: {
                            glassIcon("chevron.right")
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Next level")
                    }
                }
                // Appear only after the win animation has played.
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.5).combined(with: .opacity)
                        .animation(.spring(duration: 0.5, bounce: 0.4).delay(1.5)),
                    removal: .opacity))
            }
        }
        .animation(.default, value: show)
    }

    private func glassIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(theme.text)
            .frame(width: 64, height: 64)
    }

    private func playScreen(_ size: CGSize) -> some View {
        let boardSide = max(0, min(size.width - 48, size.height * (store.isFidget ? 0.62 : 0.45), 520))
        let targetSide = min(170, size.height * 0.19)
        return VStack(spacing: size.height * 0.022) {
            HStack {
                Spacer()
                Button {
                    store.paused = true
                } label: {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 46, height: 46)
                        .soft(theme, Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pause")
            }
            if !store.isFidget {
                TargetView(cells: store.game.target, n: store.size, theme: theme)
                    .frame(width: targetSide, height: targetSide)
                    .allowsHitTesting(false)
                StatsView(store: store, theme: theme)
            } else {
                Spacer(minLength: 0)
            }
            Color.clear
                .frame(width: boardSide, height: boardSide)
                .allowsHitTesting(false)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { rect in
                    boardRect = rect
                }
                .overlay { solvedButtons }
            if store.isFidget {
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    Slider(value: Binding(
                        get: { Double(store.data.fidgetSize) },
                        set: { value in
                            let n = Int(value.rounded())
                            if n != store.data.fidgetSize {
                                store.setFidgetSize(n)
                                Haptics.shared.tick()
                            }
                        }), in: 2...10, step: 1)
                        .tint(theme.text)
                    Text("\(store.data.fidgetSize)×\(store.data.fidgetSize)")
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                        .foregroundStyle(theme.secondary)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .frame(width: size.width, height: size.height)
    }
}

struct TargetView: View {
    let cells: [Int]
    let n: Int
    let theme: Theme

    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<n, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(0..<n, id: \.self) { c in
                        square(r * n + c)
                    }
                }
            }
        }
        .padding(6)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityLabel("Target")
    }

    private func square(_ k: Int) -> some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: geo.size.width * 0.22)
                .fill(k < cells.count && cells[k] == 1 ? Color(hex: 0x1c1c1f) : Color(hex: 0xf7f6f3))
                .strokeBorder(Color.gray.opacity(0.22), lineWidth: 1)
        }
    }
}

struct StatsView: View {
    let store: GameStore
    let theme: Theme

    private var canBuy: Bool { !(store.size == 2 && store.data.bought == 0) }

    var body: some View {
        let game = store.game
        HStack {
            item("Time", formatTime(game.seconds)).allowsHitTesting(false)
            Spacer()
            item("Moves", "\(game.moves)").allowsHitTesting(false)
            Spacer()
            buyable(item("✚ free", game.budget == nil ? "∞" : "\(game.free)"))
                // Sits in the bottom margin of the bar, so nothing moves when it appears.
                .overlay(alignment: .bottom) {
                    if let date = store.refillDate, let budget = game.budget {
                        countdown(to: date, adding: budget)
                            .fixedSize()
                            .offset(y: 15)
                            .allowsHitTesting(false)
                    }
                }
            Spacer()
            if canBuy {
                buyable(item("✚ stash", "\(store.data.bought)").soft(theme, RoundedRectangle(cornerRadius: 14)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 17)         // room for the countdown at the bottom
        .background {
            Color.clear
                .sunken(theme, RoundedRectangle(cornerRadius: 22))
                .allowsHitTesting(false)
        }
        .frame(maxWidth: 400)
    }

    private func item(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 12)).foregroundStyle(theme.secondary)
            if value == "∞" {       // unlimited can't be built from segments
                Image(systemName: "infinity")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(height: 20)
            } else {
                SegmentDisplay(text: value)
            }
        }
        .frame(minWidth: 62)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
    }

    private func countdown(to date: Date, adding budget: Int) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(date.timeIntervalSince(context.date).rounded(.up)))
            HStack(spacing: 5) {
                Text("+\(budget)").font(.system(size: 11, weight: .semibold))
                SegmentDisplay(text: String(format: "%02d:%02d:%02d", left / 3600, left / 60 % 60, left % 60),
                               height: 10)
            }
            .foregroundStyle(theme.secondary)
        }
    }

    /// A long press on the cross flips opens the purchase.
    private func buyable(_ content: some View) -> some View {
        content
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.5) {
                if canBuy { store.sheet = .buy }
            } onPressingChanged: { pressing in
                if !canBuy { return }
                if pressing { Haptics.shared.startHold() }
                else if store.sheet == nil { Haptics.shared.stopHold() }
            }
    }
}

func formatTime(_ seconds: Double) -> String {
    let s = Int(seconds)
    return "\(s / 60):" + String(format: "%02d", s % 60)
}

#Preview {
    ContentView()
}
