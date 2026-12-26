import GameKit
import Observation
import UIKit

/// Leaderboards. One per fixed level, ranked by moves, then cross flips, then time.
/// 6×6 has no end, so it shares a single board that counts solved levels.
@Observable
final class GameCenter {
    static let shared = GameCenter()

    /// Switch on once the paid developer account is active and the
    /// Game Center capability has been added in Xcode (see README).
    static let enabled = false

    static let endlessBoard = "kf.6x6.solved"

    static func board(for levelID: String) -> String {
        "kf." + levelID.replacingOccurrences(of: "-", with: "_")
    }

    struct Row: Identifiable {
        let id: Int             // position in the list
        let rank: Int
        let name: String
        let moves: Int
        let crosses: Int
        let seconds: Int
        let isMe: Bool
    }

    private(set) var isSignedIn = false

    // MARK: - Score

    // Game Center sorts by one number (lower is better here), so the three values
    // are packed into it: moves, then cross flips, then seconds.
    static func score(for game: Game) -> Int {
        min(game.moves, 999_999) * 1_000_000_000
            + min(game.used, 999) * 1_000_000
            + min(Int(game.seconds), 999_999)
    }

    // MARK: - Sign-in

    func start(onSignIn: @escaping () -> Void) {
        guard Self.enabled else { return }
        GKLocalPlayer.local.authenticateHandler = { [weak self] controller, _ in
            if let controller {
                Self.present(controller)
                return
            }
            self?.isSignedIn = GKLocalPlayer.local.isAuthenticated
            if GKLocalPlayer.local.isAuthenticated { onSignIn() }
        }
    }

    private static func present(_ controller: UIViewController) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(controller, animated: true)
    }

    // MARK: - Submit and load

    /// Returns false if it did not arrive, so it can be sent again later.
    func submit(_ score: Int, to board: String) async -> Bool {
        guard isSignedIn else { return false }
        do {
            try await GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local,
                                                leaderboardIDs: [board])
            return true
        } catch {
            return false
        }
    }

    /// The top ten of a level, plus your own entry if it is further down.
    func rows(for levelID: String) async -> [Row] {
        guard isSignedIn else { return [] }
        do {
            guard let board = try await GKLeaderboard.loadLeaderboards(IDs: [Self.board(for: levelID)]).first
            else { return [] }
            let (mine, top, _) = try await board.loadEntries(for: .global, timeScope: .allTime,
                                                             range: NSRange(location: 1, length: 10))
            var entries = top
            let me = GKLocalPlayer.local.gamePlayerID
            if let mine, !top.contains(where: { $0.player.gamePlayerID == me }) { entries.append(mine) }
            return entries.enumerated().map { i, entry in
                Row(id: i, rank: entry.rank, name: entry.player.displayName,
                    moves: entry.score / 1_000_000_000,
                    crosses: entry.score / 1_000_000 % 1_000,
                    seconds: entry.score % 1_000_000,
                    isMe: entry.player.gamePlayerID == me)
            }
        } catch {
            return []
        }
    }
}
