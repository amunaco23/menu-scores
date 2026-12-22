import Foundation

/// Decides which game gets the menu bar when several could be shown.
public enum GameSelector {
    public static let imminentWindow: TimeInterval = 15 * 60
    public static let freshFinalWindow: TimeInterval = 15 * 60

    /// Puts the game to show first. In order: a live game (unless a higher-ranked team is about to
    /// start), a final from the last 15 minutes, an upcoming game, then an older final.
    public static func ordered(_ games: [DisplayGame], now: Date) -> [DisplayGame] {
        let ranked = games.sorted { rank($0, now: now) < rank($1, now: now) }
        guard let live = ranked.first, live.phase == .live,
              let imminent = ranked.first(where: {
                  $0.phase == .pregame && $0.priority < live.priority && $0.startDate.timeIntervalSince(now) <= imminentWindow
              }) else { return ranked }
        return [imminent] + ranked.filter { $0.id != imminent.id }
    }

    private static func rank(_ game: DisplayGame, now: Date) -> (Int, Int) {
        switch game.phase {
        case .live: return (0, game.priority)
        case .final:
            let isFresh = game.endedAt.map { now.timeIntervalSince($0) < freshFinalWindow } ?? true
            return (isFresh ? 1 : 3, game.priority)
        case .pregame: return (2, game.priority)
        }
    }
}
