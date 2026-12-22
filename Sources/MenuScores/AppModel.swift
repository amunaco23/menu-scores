import AppKit
import Combine
import MenuScoresCore
import Network
import ServiceManagement

struct ScoreboardDisplay: Equatable {
    let game: DisplayGame
    let awayLogo: NSImage?
    let homeLogo: NSImage?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.game == rhs.game && lhs.awayLogo === rhs.awayLogo && lhs.homeLogo === rhs.homeLogo
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var preferences: AppPreferences { didSet { preferencesChanged(from: oldValue) } }
    @Published private(set) var display: ScoreboardDisplay?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var nextRefresh: Date?

    let teams = TrackedTeam.defaults
    let version: String = {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String else { return "Development build" }
        let build = info?["CFBundleVersion"] as? String
        return build.map { "Version \(short) (\($0))" } ?? "Version \(short)"
    }()

    private let service = ESPNService()
    private let logos = LogoCache()
    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()
    private var networkAvailable = true

    init() {
        preferences = PreferencesStore.load()
        observeSystemEvents()
        Task {
            await updateLoginItem(enabled: preferences.launchAtLogin)
            await refresh()
        }
    }

    var orderedTeams: [TrackedTeam] {
        preferences.orderedTeamIDs.compactMap { id in teams.first(where: { $0.id == id }) }
    }

    func setEnabled(_ enabled: Bool, teamID: String) {
        if enabled { preferences.enabledTeamIDs.insert(teamID) } else { preferences.enabledTeamIDs.remove(teamID) }
    }

    func moveTeams(from offsets: IndexSet, to destination: Int) {
        var ids = preferences.orderedTeamIDs
        ids.move(fromOffsets: offsets, toOffset: destination)
        preferences.orderedTeamIDs = ids
    }

    func logo(for team: TrackedTeam, dark: Bool) async -> NSImage? {
        await logos.image(for: "settings-\(team.id)-\(dark ? "dark" : "light")", url: team.logoURL(dark: dark))
    }

    /// `force` re-checks every team now; otherwise the service only contacts teams that are due.
    func refresh(force: Bool = false) async {
        refreshTask?.cancel()
        let enabled = orderedTeams.filter { preferences.enabledTeamIDs.contains($0.id) }
        let liveInterval = TimeInterval(preferences.refreshSeconds)
        let task = Task { [service] in
            let snapshot = await service.snapshot(for: enabled, liveInterval: liveInterval, force: force)
            guard !Task.isCancelled else { return }
            if let game = snapshot.games.first {
                async let away = scoreboardLogo(for: game.away, in: game)
                async let home = scoreboardLogo(for: game.home, in: game)
                let next = ScoreboardDisplay(game: game, awayLogo: await away, homeLogo: await home)
                guard !Task.isCancelled else { return }
                if next != display { display = next }
            } else if display != nil {
                display = nil
            }
            lastUpdated = Date()
            schedule(at: snapshot.nextRefresh)
        }
        refreshTask = task
        await task.value
    }

    private func scoreboardLogo(for competitor: ESPNCompetitor, in game: DisplayGame) async -> NSImage? {
        let key = "\(game.league)-\(competitor.team.id)-dark"
        if let cached = await logos.cachedImage(for: key) { return cached }
        let url = await service.preferredLogoURL(sport: game.sport, league: game.league, teamID: competitor.team.id, fallback: competitor.team.logo)
        return await logos.image(for: key, url: url)
    }

    private func schedule(at date: Date) {
        timer?.invalidate()
        let interval = max(date.timeIntervalSinceNow, 1)
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        // Tolerance lets macOS batch wake-ups with other work, which saves energy on long idle waits.
        timer.tolerance = min(interval * 0.1, 30)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        nextRefresh = Date().addingTimeInterval(interval)
    }

    private func observeSystemEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.timer?.invalidate()
                self?.refreshTask?.cancel()
            }
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refresh(force: true) }
        }
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(available: available) }
        }
        pathMonitor.start(queue: DispatchQueue(label: "MenuScores.network"))
    }

    private func networkChanged(available: Bool) {
        defer { networkAvailable = available }
        if available && !networkAvailable { Task { await refresh(force: true) } }
    }

    private func preferencesChanged(from old: AppPreferences) {
        guard preferences != old else { return }
        PreferencesStore.save(preferences)
        if preferences.launchAtLogin != old.launchAtLogin {
            Task { await updateLoginItem(enabled: preferences.launchAtLogin) }
        }
        // Layout, animation and game-state toggles only re-render; they never touch the network.
        if preferences.enabledTeamIDs != old.enabledTeamIDs
            || preferences.orderedTeamIDs != old.orderedTeamIDs
            || preferences.refreshSeconds != old.refreshSeconds {
            Task { await refresh() }
        }
    }

    private func updateLoginItem(enabled: Bool) async {
        do {
            if enabled, SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            if !enabled, SMAppService.mainApp.status == .enabled { try await SMAppService.mainApp.unregister() }
        } catch {
            // The app still works normally if macOS declines login-item registration.
        }
    }
}
