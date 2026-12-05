import Foundation

public struct TrackedTeam: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let sport: String
    public let league: String
    public let espnTeamID: String?

    public init(id: String, name: String, sport: String, league: String, espnTeamID: String? = nil) {
        self.id = id
        self.name = name
        self.sport = sport
        self.league = league
        self.espnTeamID = espnTeamID
    }

    public static let defaults: [TrackedTeam] = [
        .init(id: "lions", name: "Detroit Lions", sport: "football", league: "nfl"),
        .init(id: "pistons", name: "Detroit Pistons", sport: "basketball", league: "nba"),
        .init(id: "tigers", name: "Detroit Tigers", sport: "baseball", league: "mlb"),
        .init(id: "michigan-basketball", name: "Michigan Basketball", sport: "basketball", league: "mens-college-basketball", espnTeamID: "130"),
        .init(id: "michigan-football", name: "Michigan Football", sport: "football", league: "college-football", espnTeamID: "130"),
        .init(id: "red-wings", name: "Detroit Red Wings", sport: "hockey", league: "nhl")
    ]
}

public struct ScoreboardResponse: Decodable, Sendable {
    public let events: [ESPNEvent]
}

public struct ESPNEvent: Decodable, Sendable {
    public let id: String
    public let date: Date
    public let name: String
    public let status: ESPNStatus
    public let competitions: [ESPNCompetition]
}

public struct ESPNCompetition: Decodable, Sendable {
    public let competitors: [ESPNCompetitor]
}

public struct ESPNCompetitor: Decodable, Sendable {
    public let homeAway: String
    public let score: String?
    public let team: ESPNTeam

    public init(homeAway: String, score: String?, team: ESPNTeam) {
        self.homeAway = homeAway
        self.score = score
        self.team = team
    }
}

public struct ESPNTeam: Decodable, Sendable {
    public let id: String
    public let displayName: String
    public let abbreviation: String
    public let logo: URL?
}

public struct ESPNStatus: Decodable, Sendable {
    public let period: Int
    public let type: ESPNStatusType
}

public struct ESPNStatusType: Decodable, Sendable {
    public let state: String
    public let completed: Bool
    public let description: String
    public let detail: String
    public let shortDetail: String
}

public struct TeamResponse: Decodable, Sendable {
    public let team: TeamDetails
}

public struct TeamDetails: Decodable, Sendable {
    public let logos: [ESPNLogo]?
}

public struct ESPNLogo: Decodable, Sendable {
    public let href: URL
    public let rel: [String]
}

public enum GamePhase: Int, Sendable {
    case live = 0
    case final = 1
    case pregame = 2
}

public struct DisplayGame: Identifiable, Sendable {
    public let id: String
    public let trackedTeamID: String
    public let priority: Int
    public let sport: String
    public let league: String
    public let phase: GamePhase
    public let away: ESPNCompetitor
    public let home: ESPNCompetitor
    public let compactState: String

    public init(id: String, trackedTeamID: String, priority: Int, sport: String, league: String, phase: GamePhase, away: ESPNCompetitor, home: ESPNCompetitor, compactState: String) {
        self.id = id
        self.trackedTeamID = trackedTeamID
        self.priority = priority
        self.sport = sport
        self.league = league
        self.phase = phase
        self.away = away
        self.home = home
        self.compactState = compactState
    }
}
