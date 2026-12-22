# Menu Scores

**Live Detroit and Michigan scores, right in your Mac's menu bar.**

Menu Scores is a lightweight, native macOS menu-bar app that keeps you on top of your teams without opening a browser, an app, or a second screen. When one of your teams is about to play, a compact scoreboard — team logos, score, and game clock — appears in the menu bar. When the game is over, it quietly gets out of the way.

Built entirely in Swift with AppKit and SwiftUI for macOS Tahoe.

**[⬇ Download the latest release](https://github.com/amunaco23/menu-scores/releases/latest)** · macOS 26+ · Apple silicon

---

## Why Menu Scores

Most score apps want your attention. Menu Scores is designed to need none of it:

- **Invisible until it matters.** No icon cluttering your menu bar on off days. The matchup and start time appear six hours before a game, turn into a live score when it starts, and disappear about an hour after the final.
- **One glance, full picture.** Team logos, live score, and the period, quarter, or inning in a single compact strip.
- **Your priorities, not ours.** When several teams play at once, a live score comes first, then a fresh final, then the next matchup, with ties broken by the team order you choose. When a higher-ranked team is 15 minutes from starting, its matchup takes over.
- **Fast when it counts, idle when it doesn't.** Live games refresh as often as every 10 seconds. On off days the app makes only a few tiny requests an hour.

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
- **Upcoming** — shows the matchup and start time from six hours out, like `[logo] @ [logo] · 8:00 PM`, in your Mac's current time zone
- **Live** — refreshes automatically every 10, 15, 30, or 60 seconds
- **Final** — keeps the final score up for an hour, or for 15 minutes if another of your teams has a game coming up

### Adaptive refresh engine
Instead of downloading every league's full scoreboard on a fixed timer, Menu Scores follows each team on its own schedule:

| Team's situation | What the app does |
| --- | --- |
| Game live or about to start | Polls that one game at your live refresh rate (~20 KB per check) |
| Next game within six hours | Shows the matchup and checks for time changes every 30 minutes |
| Game over | Stops polling that game entirely |
| No game soon | Checks the schedule once an hour |

It also pauses while your Mac sleeps and catches up right away on wake. It reconnects instantly when Wi-Fi returns, and backs off on its own if the score service has a hiccup. Games that run past midnight stay on screen until they end.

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
- Turn teams on or off, and drag to reorder their priority, each shown with its team logo
- Live previews of every layout and animation
- Refresh interval, compact game state toggle, and **Launch at Login**
- One-click **Refresh Now**
- The installed version, shown in the corner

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
- A Mac with Apple silicon (M1 or later)

## Download & Install

1. Go to the **[latest release](https://github.com/amunaco23/menu-scores/releases/latest)** and download `Menu-Scores-<version>.zip` under **Assets**.
2. Double-click the zip to unpack it, then drag **Menu Scores.app** into your **Applications** folder.
3. Open **Menu Scores** from Applications.
4. The first time, macOS will say it can't verify the developer, because the app isn't notarized by Apple yet. Click **Done**, then go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Menu Scores. Confirm once, and macOS remembers your choice.

   Prefer Terminal? This clears the download flag in one step:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Menu Scores.app"
   ```

5. That's it. Menu Scores lives only in the menu bar (there's no Dock icon), so you'll see nothing until one of your teams is about to play. To open Settings right away:

   ```bash
   open "/Applications/Menu Scores.app" --args --open-settings
   ```

   After that, click the scoreboard in the menu bar whenever it's showing.

**Updating:** download the newest release and replace the app in Applications. Your settings carry over. The version you're running is shown in the bottom-left corner of Settings.

**Uninstalling:** quit from Settings (**Quit Menu Scores**), then move the app to the Trash. To remove its cached logos too, delete `~/Library/Caches/MenuScores`.

## Build from source

Requires Xcode 26 or later, or the Xcode Command Line Tools with the macOS 26 SDK. The build script picks the right SDK automatically.

```bash
git clone https://github.com/amunaco23/menu-scores.git
cd menu-scores
./scripts/build-app.sh
```

The script writes the app to `dist/Menu Scores.app` and a ready-to-share `dist/Menu-Scores-<version>.zip`.

## Architecture

Menu Scores is a Swift Package with three targets:

```
Sources/
├── MenuScoresCore/        Platform-agnostic logic
│   ├── ESPNService.swift      Concurrent scoreboard fetching, game-phase rules, state formatting
│   ├── GameSelector.swift     Picks which game gets the menu bar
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
- **Adaptive scheduling.** Each team has its own plan. An hourly schedule check finds the current or next game, a single-event request follows it live, and the app wakes only when something can actually change. One-shot timers with tolerance let macOS batch wake-ups to save energy.
- **Swift concurrency throughout.** Due teams are fetched in parallel through a `TaskGroup`, inside an `actor` that keeps network and cache state race-free.
- **No wasted work.** Logos are cached in memory and on disk, resolved logo URLs are remembered, and the menu bar only redraws when the score, logos, or appearance actually change. Changing a layout or animation never touches the network.
- **Rendered, not laid out.** The menu-bar strip is drawn as a single image, so spacing, logo sizing, and the flip animation are exact on every refresh.
- **Resilient by default.** Failed requests back off exponentially (up to 5 minutes) while the last known score stays up. Missing logos or a declined login-item request degrade gracefully and never crash the app.

### Diagnostic tool

To check what the app would show right now, from the terminal:

```bash
swift run MenuScoresDiagnostic
# NEXT_CHECK=1:15:30 PM (in 15s)
# LIVE | Detroit Red Wings 2 – Boston Bruins 1 | 2nd

swift run MenuScoresDiagnostic red-wings tigers   # check specific teams
```

## Releasing

Every release bumps the version in `Resources/Info.plist`:

- `CFBundleShortVersionString`: the user-facing version (`1.1.0`), following [semantic versioning](https://semver.org)
- `CFBundleVersion`: the build number, which goes up by one with every release

Then run `./scripts/build-app.sh` and attach the generated zip to a GitHub Release tagged `v<version>`.

## Privacy

Menu Scores has no accounts, analytics, or tracking. It only makes requests for public scoreboard data and team logos. Settings are stored locally in `UserDefaults`, and logos are cached in `~/Library/Caches/MenuScores`.

## Roadmap

- Customizable team list, including any NFL, NBA, MLB, NHL, or NCAA team
- Dropdown menu with the full day's slate
- Game notifications for start, lead changes, and finals
- Signed and notarized releases

## Disclaimer

Menu Scores is an independent personal project. It is not affiliated with, endorsed by, or sponsored by ESPN, the NFL, NBA, MLB, NHL, NCAA, or any team. Team names and logos are trademarks of their respective owners. Score data comes from publicly available ESPN endpoints, which may change without notice.

The app icon is an original blackletter **D** set in [UnifrakturMaguntia](https://github.com/google/fonts/tree/main/ofl/unifrakturmaguntia), used under the SIL Open Font License.
