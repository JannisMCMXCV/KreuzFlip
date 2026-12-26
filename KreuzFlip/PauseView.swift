import SwiftUI

struct PauseView: View {
    let store: GameStore
    let theme: Theme

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 26) {
                    Button {
                        store.paused = false
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 36))
                            .frame(width: 96, height: 96)
                            .soft(theme, Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Resume")

                    themeSwitch

                    modeButton

                    if !store.isFidget { leaderboard }

                    playedLevels

                    #if DEBUG
                    testTools
                    #endif
                }
                .frame(maxWidth: 380)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Deliberately without soft UI: the system control with its own Liquid Glass, tap and swipe.
    private var themeSwitch: some View {
        Picker("Appearance", selection: Binding(
            get: { theme.index },
            set: { i in
                store.setTheme(i)
                Haptics.shared.tick()
            })) {
            Text("Light").tag(0)
            Text("Dark").tag(1)
            Text("Deep Night").tag(2)
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
    }

    private var modeButton: some View {
        Button {
            if store.isFidget { store.load(store.data.current) } else { store.startFidget() }
            store.paused = false
        } label: {
            Text(store.isFidget ? "Level" : "Fidget")
                .frame(maxWidth: .infinity, minHeight: 50)
                .soft(theme, Capsule())
        }
        .buttonStyle(.plain)
    }

    private var leaderboard: some View {
        let game = store.game
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(store.label(store.data.current)) · Leaderboard").font(.headline)
            row("Name", "✚", "Moves", "Time").font(.caption).foregroundStyle(theme.secondary)
            if game.done {
                row("You", "\(game.used)", "\(game.moves)", formatTime(game.seconds))
                    .fontWeight(.semibold)
                    .background(theme.highlight, in: RoundedRectangle(cornerRadius: 12))
            } else {
                row("–", "", "", "").foregroundStyle(theme.secondary)
            }
        }
    }

    private func row(_ name: String, _ cross: String, _ moves: String, _ time: String) -> some View {
        HStack {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            Text(cross).frame(width: 40, alignment: .trailing)
            Text(moves).frame(width: 52, alignment: .trailing)
            Text(time).frame(width: 56, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var playedLevels: some View {
        let done = store.levels.indices.filter { store.data.games[store.levels[$0].id]?.done == true }
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Played levels").font(.headline)
                ForEach(done.reversed(), id: \.self) { i in
                    if let g = store.data.games[store.levels[i].id] {
                        HStack {
                            Text(store.label(i))
                            Spacer()
                            Text("✚ \(g.used) · \(g.moves) · \(formatTime(g.seconds))").monospacedDigit()
                        }
                        .padding(14)
                        .soft(theme, RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
    }

    #if DEBUG
    private var testTools: some View {
        VStack(spacing: 10) {
            Text("Testing only").font(.caption).foregroundStyle(theme.secondary)
            Menu("Choose level") {
                ForEach(store.levels.indices, id: \.self) { i in
                    Button(store.label(i)) {
                        store.load(i)
                        store.paused = false
                    }
                }
            }
            Button("Restart level") {
                store.restartLevel()
                store.paused = false
            }
            Button("Reset everything") {
                store.resetAll()
                store.paused = false
            }
        }
        .padding(.top, 10)
    }
    #endif
}
