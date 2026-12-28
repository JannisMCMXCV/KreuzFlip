import Foundation

struct Level {
    let n: Int
    let id: String
    var crossOnly = false
    let start: [Int]
    let target: [Int]
}

struct Game: Codable {
    var target: [Int]
    var cells: [Int]          // 1 = black, 0 = white
    var moves = 0
    var used = 0
    var budget: Int?          // nil = unlimited
    var free = 0
    var emptied: Date?        // since when the free flips have been used up
    var seconds: Double = 0
    var done = false
}

enum Mode: String, Codable {
    case levels, daily, cleanup
}

struct SaveData: Codable {
    var current = 0
    var order: [Int] = []
    var games: [String: Game] = [:]
    var bought = 0
    var theme: Int?
    var declinedAd = false
    var muteUntil: Date?
    var fidget: Bool?         // was Fidget mode open last?
    var fidgetSize = 4
    var fidgetCells: [Int] = []
    var levelSet: Int?
    var mode: Mode?
    var cleanupCurrent: Int?
    var submitted: [String]?  // level ids whose score has reached Game Center
}

enum Rules {
    static func flipRow(_ b: inout [Int], _ n: Int, _ r: Int) {
        for c in 0..<n { b[r * n + c] ^= 1 }
    }

    static func flipColumn(_ b: inout [Int], _ n: Int, _ c: Int) {
        for r in 0..<n { b[r * n + c] ^= 1 }
    }

    /// Row and column, the crossing cell only once.
    static func cross(_ b: inout [Int], _ n: Int, _ r: Int, _ c: Int) {
        flipRow(&b, n, r)
        flipColumn(&b, n, c)
        b[r * n + c] ^= 1
    }

    /// Fewest cross flips needed when rows and columns may be flipped any number of times.
    static func par(_ b: [Int], _ t: [Int], _ n: Int) -> Int {
        var best = n * n
        for mask in 0..<(1 << n) {
            var sum = 0
            for c in 0..<n {
                var d = 0
                for r in 0..<n {
                    d += b[r * n + c] ^ t[r * n + c] ^ ((mask >> r) & 1)
                }
                sum += min(d, n - d)
            }
            best = min(best, sum)
        }
        return best
    }

    static func newGame(_ level: Level) -> Game {
        let n = level.n
        var budget: Int? = nil
        if !level.crossOnly && n > 2 {
            let minimum = par(level.start, level.target, n)
            budget = n == 3 ? max(2, 2 * minimum) : minimum
        }
        return Game(target: level.target, cells: level.start, budget: budget, free: budget ?? 0)
    }
}
