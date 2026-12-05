import Foundation

public enum ScoreLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case teamClusters = "A"
    case cleanBookends = "B"
    case stateFirst = "C"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .teamClusters: "Team clusters"
        case .cleanBookends: "Clean bookends"
        case .stateFirst: "State first"
        }
    }
}

public enum ScoreAnimationStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case scorePulse = "1"
    case teamFlash = "3"
    case scoreFlip = "4"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .scorePulse: "Score pulse"
        case .teamFlash: "Team flash"
        case .scoreFlip: "Score flip"
        }
    }
}

public struct AppPreferences: Codable, Equatable, Sendable {
    public var orderedTeamIDs: [String]
    public var enabledTeamIDs: Set<String>
    public var refreshSeconds: Int
    public var showGameState: Bool
    public var launchAtLogin: Bool
    public var scoreLayout: ScoreLayout
    public var scoreAnimation: ScoreAnimationStyle

    public static let defaults = AppPreferences(
        orderedTeamIDs: TrackedTeam.defaults.map(\.id),
        enabledTeamIDs: Set(TrackedTeam.defaults.map(\.id)),
        refreshSeconds: 15,
        showGameState: true,
        launchAtLogin: true,
        scoreLayout: .cleanBookends,
        scoreAnimation: .scoreFlip
    )

    private enum CodingKeys: String, CodingKey {
        case orderedTeamIDs, enabledTeamIDs, refreshSeconds, showGameState, launchAtLogin, scoreLayout, scoreAnimation
    }

    public init(orderedTeamIDs: [String], enabledTeamIDs: Set<String>, refreshSeconds: Int, showGameState: Bool, launchAtLogin: Bool, scoreLayout: ScoreLayout, scoreAnimation: ScoreAnimationStyle) {
        self.orderedTeamIDs = orderedTeamIDs
        self.enabledTeamIDs = enabledTeamIDs
        self.refreshSeconds = refreshSeconds
        self.showGameState = showGameState
        self.launchAtLogin = launchAtLogin
        self.scoreLayout = scoreLayout
        self.scoreAnimation = scoreAnimation
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        orderedTeamIDs = try container.decode([String].self, forKey: .orderedTeamIDs)
        enabledTeamIDs = try container.decode(Set<String>.self, forKey: .enabledTeamIDs)
        refreshSeconds = try container.decode(Int.self, forKey: .refreshSeconds)
        showGameState = try container.decode(Bool.self, forKey: .showGameState)
        launchAtLogin = try container.decode(Bool.self, forKey: .launchAtLogin)
        scoreLayout = try container.decodeIfPresent(ScoreLayout.self, forKey: .scoreLayout) ?? .cleanBookends
        scoreAnimation = try container.decodeIfPresent(ScoreAnimationStyle.self, forKey: .scoreAnimation) ?? .scoreFlip
    }
}

public enum PreferencesStore {
    private static let key = "MenuScoresPreferences"

    public static func load(defaults: UserDefaults = .standard) -> AppPreferences {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else { return .defaults }
        return decoded
    }

    public static func save(_ preferences: AppPreferences, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: key) }
    }
}
