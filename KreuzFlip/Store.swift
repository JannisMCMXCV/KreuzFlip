import Foundation
import Observation

enum SheetKind {
    case buy, ad, adPlaying
}

enum CrossOutcome {
    case done(bought: Bool)
    case blocked
}

@Observable
final class GameStore {
    private(set) var data: SaveData
    private(set) var levels: [Level] = []
    private(set) var isFidget = false
    /// Changes whenever the board has to be rebuilt.
    private(set) var boardID = 0
    var paused = false
    var sheet: SheetKind?

    private let key = "kreuzflip-v1"
    private var unsaved: Double = 0

    init() {
        if let raw = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(SaveData.self, from: raw) {
            data = saved
        } else {
            data = SaveData()
        }
        buildLevels()
        let fidget = data.fidget == true      // load() resets it
        load(data.current)
        if fidget { startFidget() }
    }

    private func buildLevels() {
        levels = Levels.fixed()
        // New level set: progress starts over, purchases and theme are kept.
        if data.levelSet != Levels.version {
            data.current = 0
            data.games = [:]
            data.levelSet = Levels.version
        }
        extend(to: data.current)
    }

    /// 6×6 has no end: levels are created as they are needed.
    private func extend(to index: Int) {
        while levels.count <= index + 1 {
            levels.append(Levels.endless(levels.count - Levels.fixedCount))
        }
    }

    func save() {
        unsaved = 0
        if let raw = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(raw, forKey: key)
        }
    }

    // MARK: - Current state

    var level: Level { levels[data.current] }
    var game: Game { data.games[level.id] ?? Rules.newGame(level) }
    var size: Int { isFidget ? data.fidgetSize : level.n }
    var cells: [Int] { isFidget ? data.fidgetCells : game.cells }
    var locked: Bool { !isFidget && game.done }
    var crossOnly: Bool { !isFidget && level.crossOnly }
    var solved: Bool { !isFidget && game.cells == game.target }

    private func update(_ change: (inout Game) -> Void) {
        var g = game
        change(&g)
        data.games[level.id] = g
    }

    func label(_ index: Int) -> String {
        let l = levels[index]
        let position = levels[0...index].filter { $0.n == l.n }.count
        return "\(l.n)×\(l.n) · Level \(position)" + (l.crossOnly ? " ✚" : "")
    }

    // MARK: - Levels and Fidget

    func load(_ index: Int) {
        extend(to: max(0, index))
        data.current = max(0, index)
        if data.games[level.id] == nil { data.games[level.id] = Rules.newGame(level) }
        isFidget = false
        data.fidget = false
        refill()
        boardID += 1
        save()
    }

    func next() { load(data.current + 1) }

    func startFidget() {
        isFidget = true
        data.fidget = true
        setFidgetSize(data.fidgetSize)
    }

    func setFidgetSize(_ n: Int) {
        data.fidgetSize = n
        if data.fidgetCells.count != n * n {
            data.fidgetCells = [Int](repeating: 0, count: n * n)
        }
        boardID += 1
        save()
    }

    // MARK: - Moves

    func flip(line: Int, horizontal: Bool) {
        let n = size
        if isFidget {
            if horizontal { Rules.flipRow(&data.fidgetCells, n, line) }
            else { Rules.flipColumn(&data.fidgetCells, n, line) }
        } else {
            update { g in
                if horizontal { Rules.flipRow(&g.cells, n, line) }
                else { Rules.flipColumn(&g.cells, n, line) }
                g.moves += 1
            }
        }
    }

    func requestCross(row: Int, column: Int) -> CrossOutcome {
        let n = size
        if isFidget {
            Rules.cross(&data.fidgetCells, n, row, column)
            save()
            return .done(bought: false)
        }
        refill()
        var bought = false
        var g = game
        if g.budget != nil {
            if g.free > 0 {
                g.free -= 1
                // The 24 hours run from the last free flip. A running timer stays.
                if g.free == 0 && g.emptied == nil { g.emptied = Date() }
            } else if data.bought > 0 {
                data.bought -= 1
                bought = true
            } else {
                if let until = data.muteUntil, Date() < until {
                    Haptics.shared.no()
                } else {
                    sheet = .ad
                }
                return .blocked
            }
        }
        Rules.cross(&g.cells, n, row, column)
        g.moves += 1
        g.used += 1
        data.games[level.id] = g
        save()
        return .done(bought: bought)
    }

    func markDone() {
        update { $0.done = true }
        save()
        syncScores()
    }

    // MARK: - Game Center

    /// Sends every solved level that has not arrived yet, e.g. after playing offline.
    func syncScores() {
        guard GameCenter.shared.isSignedIn else { return }
        Task {
            let sent = Set(data.submitted ?? [])
            for (id, game) in data.games where game.done && !sent.contains(id) {
                let endless = id.hasPrefix("v\(Levels.version)-6-")
                let board = endless ? GameCenter.endlessBoard : GameCenter.board(for: id)
                let score = endless ? solvedEndless : GameCenter.score(for: game)
                if await GameCenter.shared.submit(score, to: board) {
                    data.submitted = (data.submitted ?? []) + [id]
                    save()
                }
            }
        }
    }

    private var solvedEndless: Int {
        data.games.filter { $0.key.hasPrefix("v\(Levels.version)-6-") && $0.value.done }.count
    }

    // MARK: - Time and refill

    static let refillAfter: TimeInterval = 86_400

    /// Time of the next refill while the timer is running.
    var refillDate: Date? {
        guard !isFidget, !game.done, game.budget != nil else { return nil }
        return game.emptied?.addingTimeInterval(Self.refillAfter)
    }

    private func refill() {
        let g = game
        guard let budget = g.budget, !g.done else { return }
        if let since = g.emptied {
            if Date().timeIntervalSince(since) >= Self.refillAfter {
                update {
                    $0.free += budget
                    $0.emptied = nil
                }
                save()
            }
        } else if g.free == 0 {
            update { $0.emptied = Date() }
            save()
        }
    }

    func tick(_ delta: Double) {
        guard !paused, sheet == nil, !isFidget, !game.done else { return }
        refill()
        update { $0.seconds += delta }
        unsaved += delta
        if unsaved > 5 { save() }
    }

    // MARK: - Ads and purchase (only simulated in the prototype)

    func declineAd(mute: Bool) {
        if mute { data.muteUntil = Date().addingTimeInterval(3 * 3600) }
        data.declinedAd = true
        sheet = nil
        save()
    }

    func watchAd() {
        sheet = .adPlaying
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            update { $0.free += 2 }
            sheet = nil
            save()
        }
    }

    func buy() {
        data.bought += 100
        sheet = nil
        save()
    }

    func setTheme(_ theme: Int) {
        data.theme = theme
        save()
    }

    // MARK: - Testing only

    func restartLevel() {
        data.games[level.id] = nil
        load(data.current)
    }

    func resetAll() {
        data = SaveData()
        buildLevels()
        load(0)
    }
}
