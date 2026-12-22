import Foundation
import MenuScoresCore

@main
struct Diagnostic {
    static func main() async {
        let service = ESPNService()
        let filter = Set(CommandLine.arguments.dropFirst())
        let teams = filter.isEmpty ? TrackedTeam.defaults : TrackedTeam.defaults.filter { filter.contains($0.id) }
        let snapshot = await service.snapshot(for: teams, liveInterval: 15, force: true)
        print("NEXT_CHECK=\(snapshot.nextRefresh.formatted(date: .omitted, time: .standard)) (in \(Int(snapshot.nextRefresh.timeIntervalSinceNow))s)")
        for game in snapshot.games {
            print("GAME | \(game.trackedTeamID) | \(game.phase) | \(game.away.team.abbreviation) @ \(game.home.team.abbreviation) | \(game.compactState)")
        }
        guard let game = snapshot.games.first else {
            print("NO_GAME")
            return
        }
        async let awayLogo = service.preferredLogoURL(sport: game.sport, league: game.league, teamID: game.away.team.id, fallback: game.away.team.logo)
        async let homeLogo = service.preferredLogoURL(sport: game.sport, league: game.league, teamID: game.home.team.id, fallback: game.home.team.logo)
        let logos = await (awayLogo, homeLogo)
        let phase = game.phase == .live ? "LIVE" : (game.phase == .final ? "FINAL" : "PREGAME")
        print("\(phase) | \(game.away.team.displayName) \(game.away.score ?? "-") – \(game.home.team.displayName) \(game.home.score ?? "-") | \(game.compactState)")
        print("AWAY_LOGO=\(logos.0?.absoluteString ?? "missing")")
        print("HOME_LOGO=\(logos.1?.absoluteString ?? "missing")")
    }
}
