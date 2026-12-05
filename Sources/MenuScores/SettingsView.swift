import SwiftUI
import MenuScoresCore

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Menu Scores").font(.title2.bold())
                Text("Detroit and Michigan scores in your menu bar.").foregroundStyle(.secondary)
            }

            GroupBox("Teams — drag to set priority") {
                List {
                    ForEach(model.orderedTeams) { team in
                        Toggle(isOn: Binding(
                            get: { model.preferences.enabledTeamIDs.contains(team.id) },
                            set: { model.setEnabled($0, teamID: team.id) }
                        )) {
                            HStack(spacing: 8) {
                                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                                TeamLogo(team: team, model: model)
                                Text(team.name)
                            }
                        }
                    }
                    .onMove(perform: model.moveTeams)
                }
                .frame(height: 220)
            }

            GroupBox("Score layout") {
                VStack(spacing: 7) {
                    ForEach(ScoreLayout.allCases) { layout in
                        Button {
                            model.preferences.scoreLayout = layout
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: model.preferences.scoreLayout == layout ? "circle.inset.filled" : "circle")
                                    .foregroundStyle(model.preferences.scoreLayout == layout ? Color.accentColor : .secondary)
                                Text("\(layout.rawValue) · \(layout.name)")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(width: 112, alignment: .leading)
                                LayoutPreview(layout: layout)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            GroupBox("Score-change animation — basketball excluded") {
                VStack(spacing: 7) {
                    ForEach(ScoreAnimationStyle.allCases) { style in
                        Button {
                            model.preferences.scoreAnimation = style
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: model.preferences.scoreAnimation == style ? "circle.inset.filled" : "circle")
                                    .foregroundStyle(model.preferences.scoreAnimation == style ? Color.accentColor : .secondary)
                                Text("\(style.rawValue) · \(style.name)")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(width: 104, alignment: .leading)
                                AnimationPreview(style: style)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            Form {
                Picker("Live refresh", selection: $model.preferences.refreshSeconds) {
                    Text("Every 10 seconds").tag(10)
                    Text("Every 15 seconds").tag(15)
                    Text("Every 30 seconds").tag(30)
                    Text("Every 60 seconds").tag(60)
                }
                Text("Only teams with a game on are refreshed this often. Off days use almost no network.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Show compact game state", isOn: $model.preferences.showGameState)
                Toggle("Launch at login", isOn: $model.preferences.launchAtLogin)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let updated = model.lastUpdated {
                        Text("Updated \(updated, style: .relative) ago")
                    }
                    Text(model.version)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh Now") { Task { await model.refresh(force: true) } }
                Button("Quit Menu Scores") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(22)
        .frame(width: 540, height: 850)
    }
}

private struct TeamLogo: View {
    let team: TrackedTeam
    let model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: 22, height: 22)
        .task(id: colorScheme) { image = await model.logo(for: team, dark: colorScheme == .dark) }
    }
}

private struct AnimationPreview: View {
    let style: ScoreAnimationStyle
    @State private var score = 0
    @State private var pulse = false
    @State private var flash = false
    private let rays = URL(string: "https://a.espncdn.com/i/teamlogos/mlb/500-dark/scoreboard/tb.png")!
    private let tigers = URL(string: "https://a.espncdn.com/i/teamlogos/mlb/500-dark/scoreboard/det.png")!

    var body: some View {
        HStack(spacing: 5) {
            logo(rays)
            Text("3")
            Text("–").foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Text("\(score)")
                    .contentTransition(.numericText())
                    .scaleEffect(pulse ? 1.45 : 1)
                logo(tigers)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 4)
            .background(.white.opacity(flash ? 0.28 : 0), in: RoundedRectangle(cornerRadius: 4))
            Text("▲7").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 12, weight: .semibold, design: .monospaced))
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 30)
        .background(Color.black)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onTapGesture { replay() }
        .task { replay() }
    }

    private func logo(_ url: URL) -> some View {
        AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { Color.clear }
            .frame(width: 18, height: 18)
    }

    private func replay() {
        score = 0
        pulse = false
        flash = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            switch style {
            case .scorePulse:
                score = 1
                withAnimation(.spring(response: 0.52, dampingFraction: 0.58)) { pulse = true }
                try? await Task.sleep(for: .milliseconds(850))
                withAnimation(.easeOut(duration: 0.65)) { pulse = false }
            case .teamFlash:
                score = 1
                withAnimation(.easeOut(duration: 0.25)) { flash = true }
                try? await Task.sleep(for: .milliseconds(550))
                withAnimation(.easeOut(duration: 1.05)) { flash = false }
            case .scoreFlip:
                withAnimation(.snappy(duration: 1.1)) { score = 1 }
            }
        }
    }
}

private struct LayoutPreview: View {
    let layout: ScoreLayout
    private let rays = URL(string: "https://a.espncdn.com/i/teamlogos/mlb/500-dark/scoreboard/tb.png")!
    private let tigers = URL(string: "https://a.espncdn.com/i/teamlogos/mlb/500-dark/scoreboard/det.png")!

    var body: some View {
        HStack(spacing: 5) {
            if layout == .stateFirst { Text("▲7").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary); Text("|").foregroundStyle(.tertiary) }
            logo(rays)
            Text("3")
            Text("–").foregroundStyle(.secondary)
            if layout == .cleanBookends {
                Text("0")
                logo(tigers)
            } else {
                logo(tigers)
                Text("0")
            }
            if layout != .stateFirst { Text("▲7").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary) }
        }
        .font(.system(size: 12, weight: .semibold, design: .monospaced))
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .background(Color.black)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func logo(_ url: URL) -> some View {
        AsyncImage(url: url) { image in image.resizable().scaledToFit() } placeholder: { Color.clear }
            .frame(width: 18, height: 18)
    }
}
