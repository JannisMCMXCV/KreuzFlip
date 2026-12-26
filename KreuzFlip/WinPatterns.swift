/// For each tile: the step of the win cascade at which it pops up.
enum WinPatterns {
    static let count = 10

    static func order(_ pattern: Int, _ n: Int) -> [Int] {
        let spiral = spiralOrder(n)
        return (0..<(n * n)).map { k in
            let r = k / n, c = k % n
            switch pattern {
            case 0: return spiral[k]                                  // spiral in
            case 1: return n * n - 1 - spiral[k]                      // spiral out
            case 2: return k                                          // rows
            case 3: return r * n + (r % 2 == 1 ? n - 1 - c : c)       // snake
            case 4: return r + c                                      // diagonal
            case 5: return r + n - 1 - c                              // anti-diagonal
            case 6:                                                   // rings
                let dr = abs(Double(r) - Double(n - 1) / 2)
                let dc = abs(Double(c) - Double(n - 1) / 2)
                return Int(max(dr, dc)) * 2
            case 7: return min(r, n - 1 - r) + min(c, n - 1 - c)      // corners
            case 8: return ((r + c) % 2) * n + r                      // checkerboard
            default: return c * 2 + r % 2                             // columns
            }
        }
    }

    private static func spiralOrder(_ n: Int) -> [Int] {
        var o = [Int](repeating: -1, count: n * n)
        var r = 0, c = 0, dr = 0, dc = 1
        for i in 0..<(n * n) {
            o[r * n + c] = i
            var y = r + dr, x = c + dc
            if y < 0 || x < 0 || y >= n || x >= n || o[y * n + x] >= 0 {
                (dr, dc) = (dc, -dr)
                y = r + dr
                x = c + dc
            }
            r = y
            c = x
        }
        return o
    }
}
