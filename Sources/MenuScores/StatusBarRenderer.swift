import AppKit
import MenuScoresCore

@MainActor
enum StatusBarRenderer {
    private enum Segment {
        case logo(NSImage?)
        case text(String, NSColor, NSFont)
        case gap(CGFloat)
    }

    static func render(game: DisplayGame, awayLogo: NSImage?, homeLogo: NSImage?, showState: Bool, layout: ScoreLayout) -> NSImage {
        let logoSize = NSSize(width: 18, height: 18)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        let stateFont = NSFont.systemFont(ofSize: game.sport == "baseball" && game.phase != .pregame ? 9.5 : 11.5, weight: .semibold)
        let primary = NSColor.labelColor
        let secondary = NSColor.secondaryLabelColor
        let awayScore = game.away.score ?? "0"
        let homeScore = game.home.score ?? "0"
        let matchup = "–"
        let hasState = showState && !game.compactState.isEmpty
        let separator = game.sport == "baseball" ? "" : "·"

        var segments: [Segment]
        switch layout {
        // The start time is the point of an upcoming game, so it ignores the game-state toggle.
        case _ where game.phase == .pregame:
            let teams: [Segment] = [.logo(awayLogo), .text("@", secondary, font), .logo(homeLogo)]
            let time = Segment.text(game.compactState, primary, stateFont)
            segments = layout == .stateFirst
                ? [time, .text("|", secondary, stateFont)] + teams
                : teams + [.text("·", secondary, stateFont), time]
        case .teamClusters:
            segments = [.logo(awayLogo), .text(awayScore, primary, font), .gap(2), .text(matchup, secondary, font), .gap(2), .logo(homeLogo), .text(homeScore, primary, font)]
            if hasState { segments += [.gap(3), .text(game.compactState, secondary, stateFont)] }
        case .cleanBookends:
            segments = [.logo(awayLogo), .text(awayScore, primary, font), .gap(2), .text(matchup, secondary, font), .gap(2), .text(homeScore, primary, font), .logo(homeLogo)]
            if hasState {
                segments += [.gap(3)]
                if !separator.isEmpty { segments += [.text(separator, secondary, stateFont), .gap(1)] }
                segments += [.text(game.compactState, secondary, stateFont)]
            }
        case .stateFirst:
            segments = []
            if hasState { segments += [.text(game.compactState, secondary, stateFont), .gap(2), .text("|", secondary, stateFont), .gap(2)] }
            segments += [.logo(awayLogo), .text(awayScore, primary, font), .gap(2), .text(matchup, secondary, font), .gap(2), .logo(homeLogo), .text(homeScore, primary, font)]
        }

        func width(of segment: Segment) -> CGFloat {
            switch segment {
            case .logo: logoSize.width
            case .gap(let value): value
            case .text(let value, _, let textFont): ceil((value as NSString).size(withAttributes: [.font: textFont]).width)
            }
        }
        let spacing: CGFloat = 4
        let contentWidth = segments.reduce(0) { $0 + width(of: $1) } + CGFloat(max(segments.count - 1, 0)) * spacing
        let totalWidth = contentWidth + 2
        let image = NSImage(size: NSSize(width: totalWidth, height: 22), flipped: false) { rect in
            let y = (rect.height - logoSize.height) / 2
            var x: CGFloat = 1
            for (index, segment) in segments.enumerated() {
                switch segment {
                case .logo(let logo):
                    logo?.draw(in: NSRect(x: x, y: y, width: logoSize.width, height: logoSize.height), from: .zero, operation: .sourceOver, fraction: 1)
                case .gap:
                    break
                case .text(let value, let color, let textFont):
                    let attributes: [NSAttributedString.Key: Any] = [.font: textFont, .foregroundColor: color]
                    let textHeight = ceil((value as NSString).size(withAttributes: attributes).height)
                    let centeredY = floor((rect.height - textHeight) / 2)
                    (value as NSString).draw(at: NSPoint(x: x, y: centeredY), withAttributes: attributes)
                }
                x += width(of: segment)
                if index < segments.count - 1 { x += spacing }
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    static func flipFrame(old: NSImage, new: NSImage, progress: CGFloat) -> NSImage {
        let size = NSSize(width: max(old.size.width, new.size.width), height: max(old.size.height, new.size.height))
        return NSImage(size: size, flipped: false) { rect in
            NSGraphicsContext.current?.saveGraphicsState()
            NSBezierPath(rect: rect).addClip()
            old.draw(in: NSRect(x: 0, y: progress * rect.height, width: old.size.width, height: old.size.height), from: .zero, operation: .sourceOver, fraction: 1 - progress)
            new.draw(in: NSRect(x: 0, y: -(1 - progress) * rect.height, width: new.size.width, height: new.size.height), from: .zero, operation: .sourceOver, fraction: progress)
            NSGraphicsContext.current?.restoreGraphicsState()
            return true
        }
    }

    static func gameByReplacingScores(_ game: DisplayGame, away: String, home: String) -> DisplayGame {
        DisplayGame(
            id: game.id,
            trackedTeamID: game.trackedTeamID,
            priority: game.priority,
            sport: game.sport,
            league: game.league,
            phase: game.phase,
            away: ESPNCompetitor(homeAway: game.away.homeAway, score: away, team: game.away.team),
            home: ESPNCompetitor(homeAway: game.home.homeAway, score: home, team: game.home.team),
            compactState: game.compactState,
            startDate: game.startDate,
            endedAt: game.endedAt
        )
    }
}
