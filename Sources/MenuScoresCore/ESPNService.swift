import Foundation

public actor ESPNService {
    private let session: URLSession
    private let decoder: JSONDecoder
    private var observedFinals: [String: Date]
    private let observedFinalsKey = "MenuScoresObservedFinals"

    public init(session: URLSession = .shared) {
        self.session = session
        self.decoder = JSONDecoder()
        if let stored = UserDefaults.standard.dictionary(forKey: observedFinalsKey) as? [String: Double] {
            self.observedFinals = stored.mapValues { Date(timeIntervalSince1970: $0) }
        } else {
            self.observedFinals = [:]
        }
        self.decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = value.contains(".") ? "yyyy-MM-dd'T'HH:mm:ss.SSSX" : "yyyy-MM-dd'T'HH:mmX"
            if let date = formatter.date(from: value) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ESPN date: \(value)")
        }
    }

    public func games(for teams: [TrackedTeam], now: Date = Date()) async -> [DisplayGame] {
        await withTaskGroup(of: DisplayGame?.self) { group in
            for (priority, team) in teams.enumerated() {
                group.addTask { await self.game(for: team, priority: priority, now: now) }
            }
            var games: [DisplayGame] = []
            for await game in group {
                if let game { games.append(game) }
            }
            return games.sorted {
                if $0.phase.rawValue != $1.phase.rawValue { return $0.phase.rawValue < $1.phase.rawValue }
                return $0.priority < $1.priority
            }
        }
    }

    public func preferredLogoURL(sport: String, league: String, teamID: String, fallback: URL?) async -> URL? {
        guard let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(sport)/\(league)/teams/\(teamID)") else { return fallback }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return fallback }
            let logos = try decoder.decode(TeamResponse.self, from: data).team.logos ?? []
            return logos.first(where: { $0.rel.contains("dark") && $0.rel.contains("scoreboard") })?.href
                ?? logos.first(where: { $0.rel.contains("dark") })?.href
                ?? logos.first(where: { $0.rel.contains("scoreboard") })?.href
                ?? logos.first?.href
                ?? fallback
        } catch {
            return fallback
        }
    }

    private func game(for tracked: TrackedTeam, priority: Int, now: Date) async -> DisplayGame? {
        let day = Self.dayFormatter.string(from: now)
        guard let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(tracked.sport)/\(tracked.league)/scoreboard?dates=\(day)&limit=100") else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let events = try decoder.decode(ScoreboardResponse.self, from: data).events
            var games: [DisplayGame] = []
            for event in events {
                if let game = await displayGame(event: event, tracked: tracked, priority: priority, now: now) {
                    games.append(game)
                }
            }
            return games.sorted { $0.phase.rawValue < $1.phase.rawValue }.first
        } catch {
            #if DEBUG
            print("Menu Scores scoreboard error (\(tracked.league)): \(error)")
            #endif
            return nil
        }
    }

    private func displayGame(event: ESPNEvent, tracked: TrackedTeam, priority: Int, now: Date) async -> DisplayGame? {
        guard let competition = event.competitions.first,
              let away = competition.competitors.first(where: { $0.homeAway == "away" }),
              let home = competition.competitors.first(where: { $0.homeAway == "home" }) else { return nil }
        let competitors = [away, home]
        let isTracked = competitors.contains {
            if let id = tracked.espnTeamID { return $0.team.id == id }
            return $0.team.displayName.localizedCaseInsensitiveContains(tracked.name.replacingOccurrences(of: "Detroit ", with: ""))
                || $0.team.displayName == tracked.name
        }
        guard isTracked else { return nil }

        let phase: GamePhase
        if event.status.type.state == "in" {
            phase = .live
        } else if event.status.type.completed {
            let endedAt = await actualEndTime(eventID: event.id, sport: tracked.sport, league: tracked.league)
                ?? firstObservedFinal(eventID: event.id, now: now)
            guard now.timeIntervalSince(endedAt) <= 60 * 60 else { return nil }
            phase = .final
        } else {
            let untilStart = event.date.timeIntervalSince(now)
            guard untilStart >= -120 && untilStart <= 15 * 60 else { return nil }
            phase = .pregame
        }

        return DisplayGame(
            id: event.id,
            trackedTeamID: tracked.id,
            priority: priority,
            sport: tracked.sport,
            league: tracked.league,
            phase: phase,
            away: away,
            home: home,
            compactState: Self.compactState(sport: tracked.sport, league: tracked.league, status: event.status, phase: phase)
        )
    }

    private func firstObservedFinal(eventID: String, now: Date) -> Date {
        if let stored = observedFinals[eventID] { return stored }
        observedFinals[eventID] = now
        let encoded = observedFinals.mapValues(\.timeIntervalSince1970)
        UserDefaults.standard.set(encoded, forKey: observedFinalsKey)
        return now
    }

    private func actualEndTime(eventID: String, sport: String, league: String) async -> Date? {
        guard let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(sport)/\(league)/summary?event=\(eventID)") else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            var timestamps: [Date] = []
            if let plays = root["plays"] { collectWallclocks(in: plays, into: &timestamps) }
            if let drives = root["drives"] { collectWallclocks(in: drives, into: &timestamps) }
            return timestamps.max()
        } catch {
            return nil
        }
    }

    private func collectWallclocks(in value: Any, into dates: inout [Date]) {
        if let dictionary = value as? [String: Any] {
            if let wallclock = dictionary["wallclock"] as? String, let date = Self.parseESPNDate(wallclock) {
                dates.append(date)
            }
            for nested in dictionary.values { collectWallclocks(in: nested, into: &dates) }
        } else if let array = value as? [Any] {
            for nested in array { collectWallclocks(in: nested, into: &dates) }
        }
    }

    public static func compactState(sport: String, league: String, status: ESPNStatus, phase: GamePhase) -> String {
        if phase == .final { return "F" }
        if phase == .pregame { return "" }
        let text = (status.type.shortDetail + " " + status.type.detail + " " + status.type.description).lowercased()
        if text.contains("half") { return "HT" }
        if text.contains("delay") { return "Delay" }
        if text.contains("intermission") { return "INT" }
        if sport == "baseball" {
            if text.contains("top") { return "▲\(status.period)" }
            if text.contains("bottom") { return "▼\(status.period)" }
            if text.contains("middle") { return "Mid \(status.period)" }
            if text.contains("end") { return "End \(status.period)" }
            return "\(status.period)"
        }
        if league == "mens-college-basketball" {
            if status.period <= 2 { return status.period == 1 ? "1st" : "2nd" }
            return status.period == 3 ? "OT" : "\(status.period - 2)OT"
        }
        if sport == "hockey" {
            if status.period <= 3 { return ["1st", "2nd", "3rd"][status.period - 1] }
            return status.period == 4 ? "OT" : "SO"
        }
        if sport == "football" || league == "nba" {
            return status.period <= 4 ? "Q\(max(status.period, 1))" : (status.period == 5 ? "OT" : "\(status.period - 4)OT")
        }
        return status.type.shortDetail
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Detroit")
        formatter.dateFormat = "yyyyMMdd"
        return formatter
    }()

    private static func parseESPNDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = value.contains(".") ? "yyyy-MM-dd'T'HH:mm:ss.SSSX" : "yyyy-MM-dd'T'HH:mm:ssX"
        return formatter.date(from: value)
    }
}
