import SwiftUI

struct PauseView: View {
    let store: GameStore
    let theme: Theme
    @State private var online: [GameCenter.Row] = []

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

                    modeSwitch

                    if !store.isFidget && store.mode == .levels { leaderboard }

                    if store.mode != .daily { playedLevels }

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

    /// 0 Levels, 1 Daily, 2 Cleanup, 3 Fidget
    private var modeSwitch: some View {
        let modes: [Mode] = [.levels, .daily, .cleanup]
        return Picker("Mode", selection: Binding(
            get: { store.isFidget ? 3 : modes.firstIndex(of: store.mode) ?? 0 },
            set: { i in
                if i == 3 { store.startFidget() } else { store.open(modes[i]) }
                store.paused = false
                Haptics.shared.tick()
            })) {
            Text("Levels").tag(0)
            Text("Daily").tag(1)
            Text("Cleanup").tag(2)
            Text("Fidget").tag(3)
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
    }

    private var leaderboard: some View {
        let game = store.game
        let levelID = store.level.id
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(store.label(store.position)) · Leaderboard").font(.headline)
            row("Name", "Moves", "✚", "Time").font(.caption).foregroundStyle(theme.secondary)
            ForEach(online) { entry in
                highlighted(row("\(entry.rank). \(entry.name)", "\(entry.moves)", "\(entry.crosses)",
                                formatTime(Double(entry.seconds))), entry.isMe)
            }
            // Your own result shows at once, even before (or without) Game Center.
            if game.done && !online.contains(where: \.isMe) {
                highlighted(row("You", "\(game.moves)", "\(game.used)", formatTime(game.seconds)), true)
            } else if online.isEmpty {
                row("–", "", "", "").foregroundStyle(theme.secondary)
            }
        }
        .task(id: "\(levelID) \(game.done) \(GameCenter.shared.isSignedIn)") {
            online = []
            online = await GameCenter.shared.rows(for: levelID)
        }
    }

    private func highlighted(_ content: some View, _ on: Bool) -> some View {
        content
            .fontWeight(on ? .semibold : .regular)
            .background(on ? theme.highlight : .clear, in: RoundedRectangle(cornerRadius: 12))
    }

    private func row(_ name: String, _ moves: String, _ cross: String, _ time: String) -> some View {
        HStack {
            Text(name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(moves).frame(width: 52, alignment: .trailing)
            Text(cross).frame(width: 40, alignment: .trailing)
            Text(time).frame(width: 56, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var playedLevels: some View {
        let done = store.path.indices.filter { store.data.games[store.path[$0].id]?.done == true }
        if !done.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Played levels").font(.headline)
                ForEach(done.reversed(), id: \.self) { i in
                    if let g = store.data.games[store.path[i].id] {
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
            if store.mode != .daily {
                Menu("Choose level") {
                    ForEach(store.path.indices, id: \.self) { i in
                        Button(store.label(i)) {
                            store.load(i)
                            store.paused = false
                        }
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
