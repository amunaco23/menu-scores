import Foundation

public struct ScoreSnapshot: Sendable {
    public let games: [DisplayGame]
    public let nextRefresh: Date
}

/// Follows each team with a schedule check (hourly) that picks its current or next game, and a
/// single-event request (~20 KB) that tracks that game. Each team is fetched only when its own
/// schedule says something can change. ESPN's "next event" pointer drops games in progress and
/// sometimes skips upcoming ones, so it only supplements the day's scoreboard and team schedule.
public actor ESPNService {
    private struct TeamState {
        var candidates: [ScheduledEvent] = []
        var finished: Set<ScheduledEvent> = []
        var tracked: ScheduledEvent?
        var event: ESPNEvent?
        var lingeringFinal: ESPNEvent?
        var nextDiscovery: Date = .distantPast
        var nextEventFetch: Date = .distantPast
        var lastEventFetch: Date = .distantPast
        var failures = 0
    }

    public static let upcomingWindow: TimeInterval = 6 * 60 * 60
    public static let finalDisplayWindow: TimeInterval = 60 * 60
    private static let pregameGrace: TimeInterval = 30 * 60
    private static let discoveryInterval: TimeInterval = 60 * 60
    private static let startedGameLookback: TimeInterval = 8 * 60 * 60
    private static let maxBackoff: TimeInterval = 5 * 60
    private static let maxSleep: TimeInterval = 30 * 60
    private static let base = "https://site.api.espn.com/apis/site/v2/sports"

    private let session: URLSession
    private let decoder: JSONDecoder
    private var states: [String: TeamState] = [:]
    private var endTimes: [String: Date]
    private var seenLive: Set<String> = []
    private var logoURLs: [String: URL] = [:]
    private let endTimesKey = "MenuScoresObservedFinals"

    public init(session: URLSession = ESPNService.makeSession()) {
        self.session = session
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            if let date = Self.parseESPNDate(value) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ESPN date: \(value)")
        }
        let stored = UserDefaults.standard.dictionary(forKey: endTimesKey) as? [String: Double] ?? [:]
        self.endTimes = stored.mapValues { Date(timeIntervalSince1970: $0) }
    }

    public static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }

    /// Updates only the teams that are due (or all of them when `force` is set) and returns the
    /// games to display plus the earliest moment anything could change.
    public func snapshot(for teams: [TrackedTeam], liveInterval: TimeInterval, force: Bool = false, now: Date = Date()) async -> ScoreSnapshot {
        await withTaskGroup(of: Void.self) { group in
            for team in teams {
                group.addTask { await self.update(team, liveInterval: liveInterval, force: force, now: now) }
            }
        }

        var games: [DisplayGame] = []
        var wake = now.addingTimeInterval(Self.maxSleep)
        for (priority, team) in teams.enumerated() {
            guard let state = states[team.id] else { continue }
            wake = min(wake, state.nextDiscovery)
            if state.tracked != nil { wake = min(wake, state.nextEventFetch) }
            for event in [state.event, state.lingeringFinal].compactMap({ $0 }) {
                guard let (game, changes) = await displayGame(event: event, tracked: team, priority: priority, now: now) else { continue }
                games.append(game)
                for change in changes where change > now { wake = min(wake, change) }
            }
        }
        games = GameSelector.ordered(games, now: now)
        return ScoreSnapshot(games: games, nextRefresh: max(wake, now.addingTimeInterval(1)))
    }

    public func games(for teams: [TrackedTeam], now: Date = Date()) async -> [DisplayGame] {
        await snapshot(for: teams, liveInterval: 15, force: true, now: now).games
    }

    public func preferredLogoURL(sport: String, league: String, teamID: String, fallback: URL?) async -> URL? {
        let key = "\(league)-\(teamID)"
        if let cached = logoURLs[key] { return cached }
        guard let url = URL(string: "\(Self.base)/\(sport)/\(league)/teams/\(teamID)") else { return fallback }
        do {
            let logos = try await fetch(TeamResponse.self, from: url).team.logos ?? []
            let resolved = logos.first(where: { $0.rel.contains("dark") && $0.rel.contains("scoreboard") })?.href
                ?? logos.first(where: { $0.rel.contains("dark") })?.href
                ?? logos.first(where: { $0.rel.contains("scoreboard") })?.href
                ?? logos.first?.href
            if let resolved { logoURLs[key] = resolved }
            return resolved ?? fallback
        } catch {
            return fallback
        }
    }

    // MARK: - Scheduling

    private func update(_ team: TrackedTeam, liveInterval: TimeInterval, force: Bool, now: Date) async {
        var state = states[team.id] ?? TeamState()

        if force || now >= state.nextDiscovery {
            do {
                state.candidates = try await findGames(for: team, now: now)
                state.nextDiscovery = now.addingTimeInterval(Self.discoveryInterval)
                state.failures = 0
            } catch {
                state.failures += 1
                state.nextDiscovery = now.addingTimeInterval(backoff(failures: state.failures, liveInterval: liveInterval))
            }
        }

        // When the tracked game turns out to be over, move straight on to the next one.
        var forceFetch = force
        for _ in 0..<3 {
            selectGame(&state, now: now)
            await refreshEvent(&state, team: team, liveInterval: liveInterval, force: forceFetch, now: now)
            forceFetch = false
            guard let tracked = state.tracked, let event = state.event, event.status.type.state == "post" else { break }
            if event.status.type.completed { state.lingeringFinal = event }
            state.finished.insert(tracked)
        }

        if let lingering = state.lingeringFinal, now.timeIntervalSince(lingering.date) > 12 * 60 * 60 {
            state.lingeringFinal = nil
        }
        states[team.id] = state
    }

    /// Stays on a live game; otherwise tracks one that has already started, then the next upcoming one.
    private func selectGame(_ state: inout TeamState, now: Date) {
        if state.event?.status.type.state == "in" { return }
        let open = state.candidates.filter { !state.finished.contains($0) }
        let started = open.filter { $0.date <= now && now.timeIntervalSince($0.date) < Self.startedGameLookback }
        let next = started.max { $0.date < $1.date } ?? open.filter { $0.date > now }.min { $0.date < $1.date }
        guard next != state.tracked else { return }
        if next?.id != state.tracked?.id { state.event = nil }
        state.tracked = next
        state.nextEventFetch = .distantPast
    }

    private func refreshEvent(_ state: inout TeamState, team: TrackedTeam, liveInterval: TimeInterval, force: Bool, now: Date) async {
        if let event = state.event, event.status.type.state == "in" {
            state.nextEventFetch = min(state.nextEventFetch, state.lastEventFetch.addingTimeInterval(liveInterval))
        }
        guard let eventID = state.tracked?.id, force || now >= state.nextEventFetch else { return }
        do {
            let event = try await fetchEvent(id: eventID, for: team)
            if event.status.type.state == "in" { seenLive.insert(event.id) }
            if event.status.type.completed && seenLive.contains(event.id) && endTimes[event.id] == nil {
                recordEndTime(now, for: event.id, now: now)
            }
            state.event = event
            state.lastEventFetch = now
            state.nextEventFetch = nextEventFetch(for: event, liveInterval: liveInterval, now: now)
            state.failures = 0
        } catch {
            state.failures += 1
            state.nextEventFetch = now.addingTimeInterval(backoff(failures: state.failures, liveInterval: liveInterval))
        }
    }

    private func nextEventFetch(for event: ESPNEvent, liveInterval: TimeInterval, now: Date) -> Date {
        switch event.status.type.state {
        case "in":
            return now.addingTimeInterval(liveInterval)
        case "pre":
            // Fetch as the matchup appears, then only often enough to catch a time change until it's imminent.
            let windowStart = event.date.addingTimeInterval(-Self.upcomingWindow)
            if now < windowStart { return windowStart }
            let imminent = event.date.addingTimeInterval(-GameSelector.imminentWindow)
            if now < imminent { return min(imminent, now.addingTimeInterval(Self.maxSleep)) }
            // Past start but not live yet (a late flip on ESPN's side or a delay): keep watching, then ease off.
            return now.addingTimeInterval(now.timeIntervalSince(event.date) > 3 * 60 * 60 ? 15 * 60 : liveInterval)
        default:
            // Final or postponed: the score won't change, so stop polling. The next game takes over.
            return .distantFuture
        }
    }

    private func backoff(failures: Int, liveInterval: TimeInterval) -> TimeInterval {
        min(liveInterval * pow(2, Double(min(failures, 8))), Self.maxBackoff)
    }

    // MARK: - Display rules

    private func displayGame(event: ESPNEvent, tracked: TrackedTeam, priority: Int, now: Date) async -> (DisplayGame, changes: [Date])? {
        guard let competition = event.competitions.first,
              let away = competition.competitors.first(where: { $0.homeAway == "away" }),
              let home = competition.competitors.first(where: { $0.homeAway == "home" }),
              away.team.id == tracked.espnTeamID || home.team.id == tracked.espnTeamID else { return nil }

        let phase: GamePhase
        var endedAt: Date?
        var changes: [Date] = []
        if event.status.type.state == "in" {
            phase = .live
        } else if event.status.type.completed {
            let ended = await endTime(for: event, tracked: tracked, now: now)
            let hideAt = ended.addingTimeInterval(Self.finalDisplayWindow)
            guard now < hideAt else { return nil }
            phase = .final
            endedAt = ended
            changes = [ended.addingTimeInterval(GameSelector.freshFinalWindow), hideAt]
        } else if event.status.type.state == "pre" {
            let untilStart = event.date.timeIntervalSince(now)
            guard untilStart <= Self.upcomingWindow, untilStart >= -Self.pregameGrace else { return nil }
            phase = .pregame
            changes = [event.date.addingTimeInterval(Self.pregameGrace)]
        } else {
            return nil
        }

        let game = DisplayGame(
            id: event.id,
            trackedTeamID: tracked.id,
            priority: priority,
            sport: tracked.sport,
            league: tracked.league,
            phase: phase,
            away: away,
            home: home,
            compactState: phase == .pregame
                ? Self.startTime(event.date, isSet: competition.timeValid ?? true)
                : Self.compactState(sport: tracked.sport, league: tracked.league, status: event.status, phase: phase),
            startDate: event.date,
            endedAt: endedAt
        )
        return (game, changes)
    }

    /// When the game ended. Watched games record this as they finish; for games that finished
    /// while the app wasn't running, the (large) summary is fetched once and the answer is kept.
    private func endTime(for event: ESPNEvent, tracked: TrackedTeam, now: Date) async -> Date {
        if let stored = endTimes[event.id] { return stored }
        if now.timeIntervalSince(event.date) > 8 * 60 * 60 { return event.date }
        let ended = await actualEndTime(eventID: event.id, sport: tracked.sport, league: tracked.league) ?? now
        recordEndTime(ended, for: event.id, now: now)
        return ended
    }

    private func recordEndTime(_ date: Date, for eventID: String, now: Date) {
        endTimes[eventID] = date
        endTimes = endTimes.filter { now.timeIntervalSince($0.value) < 3 * 24 * 60 * 60 }
        UserDefaults.standard.set(endTimes.mapValues(\.timeIntervalSince1970), forKey: endTimesKey)
    }

    // MARK: - Networking

    /// Today's scoreboard covers every league, including postseason. Michigan's schedule is added
    /// because college scoreboards can leave out unranked teams.
    private func findGames(for team: TrackedTeam, now: Date) async throws -> [ScheduledEvent] {
        let path = "\(Self.base)/\(team.sport)/\(team.league)"
        var games: Set<ScheduledEvent> = []

        var days = [Self.dayFormatter.string(from: now)]
        if Calendar.detroit.component(.hour, from: now) < 6 {
            days.append(Self.dayFormatter.string(from: now.addingTimeInterval(-24 * 60 * 60)))
        }
        for day in days {
            guard let url = URL(string: "\(path)/scoreboard?dates=\(day)&limit=100") else { continue }
            let events = try await fetch(TeamFilteredScoreboard.self, from: url).events
            games.formUnion(events.filter { $0.teamIDs.contains(team.espnTeamID) }.map(\.scheduled))
        }
        if team.league.contains("college"), let url = URL(string: "\(path)/teams/\(team.espnTeamID)/schedule") {
            games.formUnion(try await fetch(SeasonScheduleResponse.self, from: url).events)
        }
        if let url = URL(string: "\(path)/teams/\(team.espnTeamID)"),
           let pointer = try? await fetch(TeamScheduleResponse.self, from: url) {
            games.formUnion(pointer.team.nextEvent ?? [])
        }
        return Array(games)
    }

    private func fetchEvent(id: String, for team: TrackedTeam) async throws -> ESPNEvent {
        guard let url = URL(string: "\(Self.base)/\(team.sport)/\(team.league)/scoreboard/\(id)") else { throw URLError(.badURL) }
        return try await fetch(ESPNEvent.self, from: url)
    }

    private func fetch<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decoder.decode(T.self, from: data)
    }

    private func actualEndTime(eventID: String, sport: String, league: String) async -> Date? {
        guard let url = URL(string: "\(Self.base)/\(sport)/\(league)/summary?event=\(eventID)") else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            var latest: Date?
            if let plays = root["plays"] { collectWallclocks(in: plays, latest: &latest) }
            if let drives = root["drives"] { collectWallclocks(in: drives, latest: &latest) }
            return latest
        } catch {
            return nil
        }
    }

    private func collectWallclocks(in value: Any, latest: inout Date?) {
        if let dictionary = value as? [String: Any] {
            if let wallclock = dictionary["wallclock"] as? String, let date = Self.parseESPNDate(wallclock) {
                latest = max(latest ?? date, date)
            }
            for nested in dictionary.values { collectWallclocks(in: nested, latest: &latest) }
        } else if let array = value as? [Any] {
            for nested in array { collectWallclocks(in: nested, latest: &latest) }
        }
    }

    // MARK: - Formatting

    public static func compactState(sport: String, league: String, status: ESPNStatus, phase: GamePhase) -> String {
        if phase == .final { return "F" }
        if phase == .pregame { return "" }
        // Match the status itself: "1st Half" and "2nd Half" also contain "half".
        if status.type.description.lowercased() == "halftime" { return "HT" }
        let text = (status.type.shortDetail + " " + status.type.detail + " " + status.type.description).lowercased()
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
            if status.period <= 3 { return ["1st", "2nd", "3rd"][max(status.period, 1) - 1] }
            return status.period == 4 ? "OT" : "SO"
        }
        if sport == "football" || league == "nba" {
            return status.period <= 4 ? "Q\(max(status.period, 1))" : (status.period == 5 ? "OT" : "\(status.period - 4)OT")
        }
        return status.type.shortDetail
    }

    /// Start time in the Mac's current time zone and clock style (12- or 24-hour).
    static func startTime(_ date: Date, isSet: Bool, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent) -> String {
        guard isSet else { return "TBD" }
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Detroit")
        formatter.dateFormat = "yyyyMMdd"
        return formatter
    }()

    private static let minuteFormatter = makeFormatter("yyyy-MM-dd'T'HH:mmX")
    private static let secondFormatter = makeFormatter("yyyy-MM-dd'T'HH:mm:ssX")
    private static let fractionalFormatter = makeFormatter("yyyy-MM-dd'T'HH:mm:ss.SSSX")

    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        return formatter
    }

    private static func parseESPNDate(_ value: String) -> Date? {
        if value.contains(".") { return fractionalFormatter.date(from: value) }
        return secondFormatter.date(from: value) ?? minuteFormatter.date(from: value)
    }
}

private struct TeamFilteredScoreboard: Decodable {
    struct Event: Decodable {
        struct Competition: Decodable {
            struct Competitor: Decodable { let id: String }
            let competitors: [Competitor]
        }
        let id: String
        let date: Date
        let competitions: [Competition]
        var teamIDs: [String] { competitions.flatMap { $0.competitors.map(\.id) } }
        var scheduled: ScheduledEvent { ScheduledEvent(id: id, date: date) }
    }
    let events: [Event]
}

private extension Calendar {
    static let detroit: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Detroit")!
        return calendar
    }()
}
