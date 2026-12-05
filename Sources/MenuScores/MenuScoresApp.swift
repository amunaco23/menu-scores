import AppKit
import Combine
import MenuScoresCore
import QuartzCore
import SwiftUI

@main
@MainActor
final class MenuScoresApp: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var previousScores: [String: (away: String, home: String)] = [:]
    private var animationTask: Task<Void, Never>?

    static func main() {
        let app = NSApplication.shared
        let delegate = MenuScoresApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.isVisible = false
        statusItem.button?.target = self
        statusItem.button?.action = #selector(openSettings)
        statusItem.button?.sendAction(on: [.leftMouseUp])

        let appearance = model.$preferences.removeDuplicates {
            $0.scoreLayout == $1.scoreLayout && $0.showGameState == $1.showGameState && $0.scoreAnimation == $1.scoreAnimation
        }
        Publishers.CombineLatest(model.$display.removeDuplicates(), appearance)
            .receive(on: RunLoop.main)
            .sink { [weak self] display, preferences in
                self?.updateStatus(game: display?.game, away: display?.awayLogo, home: display?.homeLogo, preferences: preferences)
            }
            .store(in: &cancellables)

        if ProcessInfo.processInfo.environment["MENU_SCORES_OPEN_SETTINGS"] == "1"
            || ProcessInfo.processInfo.arguments.contains("--open-settings") {
            DispatchQueue.main.async { self.openSettings() }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func updateStatus(game: MenuScoresCore.DisplayGame?, away: NSImage?, home: NSImage?, preferences: AppPreferences) {
        guard let game else {
            statusItem.isVisible = false
            return
        }
        let newScores = (away: game.away.score ?? "0", home: game.home.score ?? "0")
        let oldScores = previousScores[game.id]
        previousScores[game.id] = newScores
        let scoreChanged = oldScores.map { $0.away != newScores.away || $0.home != newScores.home } ?? false
        let image = StatusBarRenderer.render(game: game, awayLogo: away, homeLogo: home, showState: preferences.showGameState, layout: preferences.scoreLayout)
        statusItem.length = image.size.width + 8
        statusItem.button?.image = image
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.toolTip = "\(game.away.team.displayName) at \(game.home.team.displayName)"
        statusItem.isVisible = true
        if scoreChanged && game.sport != "basketball", let oldScores {
            animateScoreChange(style: preferences.scoreAnimation, oldScores: oldScores, game: game, away: away, home: home, preferences: preferences, finalImage: image)
        }
    }

    private func animateScoreChange(style: ScoreAnimationStyle, oldScores: (away: String, home: String), game: MenuScoresCore.DisplayGame, away: NSImage?, home: NSImage?, preferences: AppPreferences, finalImage: NSImage) {
        animationTask?.cancel()
        guard let button = statusItem.button else { return }
        button.wantsLayer = true
        switch style {
        case .scorePulse:
            let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
            pulse.values = [1.0, 1.24, 1.08, 1.0]
            pulse.keyTimes = [0, 0.2, 0.5, 1]
            pulse.duration = 1.65
            pulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
            button.layer?.add(pulse, forKey: "menuScoresPulse")
        case .teamFlash:
            let flash = CABasicAnimation(keyPath: "backgroundColor")
            flash.fromValue = NSColor.white.withAlphaComponent(0.34).cgColor
            flash.toValue = NSColor.clear.cgColor
            flash.duration = 1.9
            flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
            button.layer?.cornerRadius = 5
            button.layer?.add(flash, forKey: "menuScoresFlash")
        case .scoreFlip:
            let oldGame = StatusBarRenderer.gameByReplacingScores(game, away: oldScores.away, home: oldScores.home)
            let oldImage = StatusBarRenderer.render(game: oldGame, awayLogo: away, homeLogo: home, showState: preferences.showGameState, layout: preferences.scoreLayout)
            animationTask = Task { @MainActor [weak self] in
                let frames = 28
                for frame in 0...frames {
                    guard !Task.isCancelled else { return }
                    let progress = CGFloat(frame) / CGFloat(frames)
                    self?.statusItem.button?.image = StatusBarRenderer.flipFrame(old: oldImage, new: finalImage, progress: progress)
                    try? await Task.sleep(for: .milliseconds(40))
                }
                self?.statusItem.button?.image = finalImage
            }
        }
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(model: model))
            let window = NSWindow(contentViewController: controller)
            window.title = "Menu Scores Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
