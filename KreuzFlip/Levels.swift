import Foundation

/// All levels are computed, but from fixed seeds: every device gets the same ones.
/// Each target is reached from the start by legal moves, so it is always solvable.
enum Levels {
    static let version = 2
    private static let sizes = [(n: 2, count: 8), (n: 3, count: 16), (n: 4, count: 32), (n: 5, count: 64)]
    static let fixedCount = 120
    static let cleanupCount = 112

    static func fixed() -> [Level] {
        small() + large(seeds: 0)
    }

    /// Cleanup: from a messy board to all black, with its own puzzles from 3×3 up
    /// (2×2 would get dull quickly).
    static func cleanup() -> [Level] {
        large(seeds: 500_000).map(cleaned)
    }

    static func endlessCleanup(_ k: Int) -> Level {
        cleaned(endless(k, seeds: 500_000))
    }

    /// The same puzzle for everyone on the same calendar day, without a server.
    static func daily(_ date: Date = Date()) -> Level {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        let key = parts.year! * 10_000 + parts.month! * 100 + parts.day!
        var random = Seeded(seed: UInt64(key))
        return make(n: 5, id: "daily-\(key)", seed: UInt64(key), par: 3 + random.below(3),
                    crosses: nil, avoid: [])
    }

    /// Inverting every tile keeps the number of cross flips needed.
    private static func cleaned(_ level: Level) -> Level {
        Level(n: level.n, id: "c-" + level.id, crossOnly: level.crossOnly,
              start: level.target.map { $0 ^ 1 }, target: [Int](repeating: 1, count: level.n * level.n))
    }

    private static func large(seeds: Int) -> [Level] {
        var list: [Level] = []
        for (n, count) in sizes where n > 2 {
            var used: Set<[Int]> = []
            for i in 0..<count {
                let par: Int
                switch n {
                case 3: par = i < count / 2 ? 1 : 2
                case 4: par = 1 + i * 4 / count      // 1...4
                default: par = 3 + i * 4 / count     // 3...6
                }
                let crosses = (i + 1) % 5 == 0 ? 2 + i * 3 / count : nil
                let level = make(n: n, id: "v2-\(n)-\(i)", seed: UInt64(seeds + n * 10_000 + i),
                                 par: par, crosses: crosses, avoid: used)
                used.insert(level.target)
                list.append(level)
            }
        }
        return list
    }

    /// Level k (from 0) in the open-ended 6×6 range; par rises by one every 20 levels.
    static func endless(_ k: Int, seeds: Int = 0) -> Level {
        make(n: 6, id: "v2-6-\(k)", seed: UInt64(seeds + 60_000 + k), par: min(9, 4 + k / 20),
             crosses: (k + 1) % 5 == 0 ? min(6, 3 + k / 40) : nil, avoid: [])
    }

    /// 2×2: eight of the 16 patterns. The last one is “all white” and starts black.
    private static func small() -> [Level] {
        var random = Seeded(seed: 2)
        let first = [3, 6, 1]
        var rest = (1..<16).filter { !first.contains($0) }
        for i in stride(from: rest.count - 1, to: 0, by: -1) {
            rest.swapAt(i, random.below(i + 1))
        }
        return (first + rest.prefix(4) + [0]).map { p in
            Level(n: 2, id: "v2-2-\(p)",
                  start: [Int](repeating: p == 0 ? 1 : 0, count: 4),
                  target: (0..<4).map { (p >> $0) & 1 })
        }
    }

    private static func make(n: Int, id: String, seed: UInt64, par: Int, crosses: Int?,
                             avoid: Set<[Int]>) -> Level {
        var random = Seeded(seed: seed)
        let start = [Int](repeating: 0, count: n * n)
        var target = start
        var tries = 0
        repeat {
            tries += 1
            target = start
            if let crosses {        // “cross only”: nothing but cross flips
                for _ in 0..<crosses {
                    Rules.cross(&target, n, random.below(n), random.below(n))
                }
            } else {
                for k in 0..<n {
                    if random.below(2) == 1 { Rules.flipRow(&target, n, k) }
                    if random.below(2) == 1 { Rules.flipColumn(&target, n, k) }
                }
                // Modulo rows and columns, a cross flip acts like a single cell.
                var cells: Set<Int> = []
                while cells.count < par { cells.insert(random.below(n * n)) }
                for cell in cells { target[cell] ^= 1 }
            }
        } while tries < 500 && (target == start || avoid.contains(target)
                                || (crosses == nil && Rules.par(start, target, n) != par))
        return Level(n: n, id: id, crossOnly: crosses != nil, start: start, target: target)
    }
}

/// Small random generator that computes the same everywhere (SplitMix64).
private struct Seeded {
    var seed: UInt64

    mutating func below(_ bound: Int) -> Int {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((z ^ (z >> 31)) % UInt64(bound))
    }
}
