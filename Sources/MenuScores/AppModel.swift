import AppKit
import Combine
import MenuScoresCore
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published var preferences: AppPreferences { didSet { preferencesChanged() } }
    @Published private(set) var currentGame: DisplayGame?
    @Published private(set) var awayLogo: NSImage?
    @Published private(set) var homeLogo: NSImage?
    @Published private(set) var lastUpdated: Date?

    let teams = TrackedTeam.defaults
    private let service = ESPNService()
    private let logos = LogoCache()
    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var applyingInitialLoginSetting = true

    init() {
        preferences = PreferencesStore.load()
        configureTimer()
        Task {
            await updateLoginItem(enabled: preferences.launchAtLogin)
            applyingInitialLoginSetting = false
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

    func refresh() async {
        refreshTask?.cancel()
        let task = Task { [service] in
            let enabled = orderedTeams.filter { preferences.enabledTeamIDs.contains($0.id) }
            let games = await service.games(for: enabled)
            guard !Task.isCancelled else { return }
            if let game = games.first {
                async let awayURL = service.preferredLogoURL(sport: game.sport, league: game.league, teamID: game.away.team.id, fallback: game.away.team.logo)
                async let homeURL = service.preferredLogoURL(sport: game.sport, league: game.league, teamID: game.home.team.id, fallback: game.home.team.logo)
                let (aURL, hURL) = await (awayURL, homeURL)
                async let aImage = logos.image(for: "\(game.league)-\(game.away.team.id)-dark", url: aURL)
                async let hImage = logos.image(for: "\(game.league)-\(game.home.team.id)-dark", url: hURL)
                let images = await (aImage, hImage)
                guard !Task.isCancelled else { return }
                currentGame = game
                awayLogo = images.0
                homeLogo = images.1
            } else {
                currentGame = nil
                awayLogo = nil
                homeLogo = nil
            }
            lastUpdated = Date()
        }
        refreshTask = task
        await task.value
    }

    private func preferencesChanged() {
        PreferencesStore.save(preferences)
        configureTimer()
        if !applyingInitialLoginSetting { Task { await updateLoginItem(enabled: preferences.launchAtLogin) } }
        Task { await refresh() }
    }

    private func configureTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(preferences.refreshSeconds), repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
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
