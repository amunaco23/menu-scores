# Menu Scores

**Live Detroit and Michigan scores, right in your Mac's menu bar.**

Menu Scores is a lightweight, native macOS menu-bar app that keeps you on top of your teams without opening a browser, an app, or a second screen. When one of your teams is about to play, a compact scoreboard — team logos, score, and game clock — appears in the menu bar. When the game is over, it quietly gets out of the way.

Built entirely in Swift with AppKit and SwiftUI for macOS Tahoe.

---

## Why Menu Scores

Most score apps want your attention. Menu Scores is designed to need none of it:

- **Invisible until it matters.** No icon cluttering your menu bar on off days. The scoreboard appears 15 minutes before first pitch, puck drop, or kickoff, and disappears about an hour after the final.
- **One glance, full picture.** Team logos, live score, and the period, quarter, or inning in a single compact strip.
- **Your priorities, not ours.** When several teams play at once, the app shows a live game before a final and a final before a pregame, and breaks ties using the team order you choose.

## Features

### Live scoreboard in the menu bar
- Crisp team logos (dark scoreboard variants, cached locally for instant display)
- Monospaced digits so the strip never jitters as scores change
- Sport-aware game state, condensed to fit:

| Sport | Examples |
| --- | --- |
| NFL & college football | `Q1` · `Q4` · `HT` · `OT` |
| NBA | `Q3` · `OT` · `2OT` |
| College basketball | `1st` · `2nd` · `OT` |
| MLB | `▲7` · `▼9` · `Mid 5` · `End 8` |
| NHL | `1st` · `3rd` · `INT` · `OT` · `SO` |

### Smart game lifecycle
- **Pregame** — shows the matchup 15 minutes before start time
- **Live** — refreshes automatically every 15, 30, or 60 seconds
- **Final** — keeps the final score up for roughly an hour, measured from the game's actual last play when that data is available

### Score-change animations
Know the moment someone scores, even out of the corner of your eye. Choose one of three styles:
1. **Score pulse** — the scoreboard briefly swells and settles
2. **Team flash** — a soft highlight sweeps across the strip
3. **Score flip** — the old score rolls up and out as the new one rolls in

Basketball is deliberately excluded. Scores change too often for an animation to mean anything.

### Three layouts
| Layout | Shape |
| --- | --- |
| **A · Team clusters** | `[logo] 3 – [logo] 0  ▲7` |
| **B · Clean bookends** (default) | `[logo] 3 – 0 [logo]  ▲7` |
| **C · State first** | `▲7 \| [logo] 3 – [logo] 0` |

### Thoughtful settings
Click the scoreboard to open Settings:
- Turn teams on or off, and drag to reorder their priority
- Live previews of every layout and animation
- Refresh interval, compact game state toggle, and **Launch at Login**
- One-click **Refresh Now**

## Teams

Out of the box, Menu Scores follows six Detroit and Michigan teams, in this default priority order:

1. Detroit Lions — NFL
2. Detroit Pistons — NBA
3. Detroit Tigers — MLB
4. Michigan Wolverines Basketball — NCAA
5. Michigan Wolverines Football — NCAA
6. Detroit Red Wings — NHL

## Requirements

- macOS 26 (Tahoe) or later
- Apple silicon or Intel Mac
- Swift 6.2 toolchain (Xcode 26 or later) to build from source

## Installation

### Build from source

```bash
git clone https://github.com/amunaco23/menu-scores.git
cd menu-scores
./scripts/build-app.sh
```

The finished app is written to `dist/Menu Scores.app`. Drag it into `/Applications` and launch it.

> **First launch on a new Mac:** the build is ad-hoc signed. If macOS blocks it, open **System Settings → Privacy & Security** and choose **Open Anyway**.

Menu Scores runs as a menu-bar–only app with no Dock icon. If no game is on, you won't see anything. That's by design. To open Settings on demand, launch it with:

```bash
open "dist/Menu Scores.app" --args --open-settings
```

## Architecture

Menu Scores is a Swift Package with three targets:

```
Sources/
├── MenuScoresCore/        Platform-agnostic logic
│   ├── ESPNService.swift      Concurrent scoreboard fetching, game-phase rules, state formatting
│   ├── Models.swift           Teams, scoreboard models, display types
│   └── Preferences.swift      Layouts, animations, persisted settings
├── MenuScores/            The macOS app
│   ├── MenuScoresApp.swift    Status item, rendering pipeline, animations
│   ├── AppModel.swift         Observable state, refresh timer, login item
│   ├── StatusBarRenderer.swift  Draws the menu-bar scoreboard image
│   ├── LogoCache.swift        On-disk logo cache
│   └── SettingsView.swift     SwiftUI settings window with live previews
└── MenuScoresDiagnostic/  Command-line tool that prints the current game
```

**Highlights**
- **Swift concurrency throughout.** Every team's scoreboard is fetched in parallel through a `TaskGroup`, inside an `actor` that keeps network and cache state race-free.
- **Rendered, not laid out.** The menu-bar strip is drawn as a single image, so spacing, logo sizing, and the flip animation are exact on every refresh.
- **Detroit time.** Schedules are resolved against `America/Detroit`, so late West Coast games land on the right day.
- **Resilient by default.** Network hiccups, missing logos, or a declined login-item request degrade gracefully and never crash the app.

### Diagnostic tool

To check what the app would show right now, from the terminal:

```bash
swift run MenuScoresDiagnostic
# LIVE | Tampa Bay Rays 3 – Detroit Tigers 0 | ▲7
```

## Privacy

Menu Scores has no accounts, analytics, or tracking. It only makes requests for public scoreboard data and team logos. Settings are stored locally in `UserDefaults`, and logos are cached in `~/Library/Caches/MenuScores`.

## Roadmap

- Customizable team list, including any NFL, NBA, MLB, NHL, or NCAA team
- Dropdown menu with the full day's slate
- Game notifications for start, lead changes, and finals
- Signed and notarized releases

## Disclaimer

Menu Scores is an independent personal project. It is not affiliated with, endorsed by, or sponsored by ESPN, the NFL, NBA, MLB, NHL, NCAA, or any team. Team names and logos are trademarks of their respective owners. Score data comes from publicly available ESPN endpoints, which may change without notice.
