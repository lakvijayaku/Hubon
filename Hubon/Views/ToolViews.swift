import SwiftUI

/// The newest copy is the one you want most often, so it gets the most room.
struct ClipsView: View {
    let model: HubModel
    private var clipboard: ClipboardModel { model.clipboard }
    @Environment(\.hubCorner) private var corner

    var body: some View {
        if clipboard.access != .allowed && clipboard.clips.isEmpty {
            ConnectPrompt(title: "Get back things you copied",
                          detail: clipboard.access == .notAsked
                              ? "macOS will ask first. Copied items stay in memory on this Mac."
                              : "In System Settings, set Hubon to Allow.",
                          button: clipboard.access == .notAsked ? "Connect" : "Open Settings") { clipboard.connect() }
        } else if clipboard.clips.isEmpty {
            VStack(spacing: 4) {
                Text("Nothing copied yet").font(.system(size: 17, weight: .semibold))
                Text("Copy something in any app and it shows up here.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(clipboard.clips) { clip in
                        ClipRow(clip: clip, isNewest: clip.id == clipboard.clips.first?.id, copied: clipboard.copiedID == clip.id, now: model.now) { clipboard.copy($0) }
                    }
                }
                .animation(Motion.quick, value: clipboard.copiedID)
            }
            .limitsHover()
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .clipShape(.rect(cornerRadius: corner, style: .continuous))
        }
    }
}

struct ClipRow: View {
    let clip: Clip
    let isNewest: Bool
    let copied: Bool
    let now: Date
    let action: (Clip) -> Void

    var body: some View {
        Button { action(clip) } label: {
            HStack(spacing: 10) {
                chip.frame(width: 28, height: 28).clipShape(.rect(cornerRadius: 8, style: .continuous))
                Text(clip.title).font(.system(size: isNewest ? 16 : 14, weight: isNewest ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                Text(copied ? "Copied" : clip.age(now: now)).font(.system(size: 12)).opacity(0.75).fixedSize()
            }
            .foregroundStyle(copied ? .black : .white)
            .padding(.leading, isNewest ? 14 : 9)
            .padding(.trailing, 16)
            .frame(height: isNewest ? 66 : 50)
            .card(copied ? .white : isNewest ? Theme.raised : Theme.card, radius: isNewest ? nil : 14)
        }
        .buttonStyle(HubButtonStyle())
        .hitTarget("clip.\(clip.title)")
    }

    @ViewBuilder private var chip: some View {
        if copied {
            icon("checkmark", .black)
        } else {
            switch clip.content {
            case .text: icon("textformat", Color(hex: 0x4E5E62))
            case .link: icon("link", Color(hex: 0x007A85))
            case .color(let hex): Self.color(hex)
            case .image: icon("photo", Color(hex: 0xC73E23))
            case .files: icon("doc", Color(hex: 0x016770))
            }
        }
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        color.overlay(Image(systemName: name).font(.system(size: 13, weight: .medium)).foregroundStyle(.white))
    }

    static func color(_ hex: String) -> Color {
        var digits = hex.dropFirst().map(String.init)
        if digits.count == 3 { digits = digits.flatMap { [$0, $0] } }
        let value = Int(digits.joined(), radix: 16) ?? 0
        return Color(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}

struct ScenesView: View {
    let model: HubModel
    private var scenes: ScenesModel { model.scenes }
    @Environment(\.hubWidth) private var width

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ForEach(WorkScene.allCases, id: \.self) { scene in
                    button(scene).frame(width: scene == .study ? (width - 20) * 0.42 : (width - 20) * 0.29)
                }
            }
            if scenes.needsAccess {
                HStack {
                    Text("The apps opened. To arrange their windows, allow Accessibility.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                        .lineLimit(1).minimumScaleFactor(0.85)
                    Spacer()
                    Pill(title: "Open Settings", look: .bright) { SystemSettings.open(.accessibility) }
                }
            }
        }
    }

    private func button(_ scene: WorkScene) -> some View {
        let isOn = scenes.active == scene
        return Button { model.toggle(scene) } label: {
            VStack(alignment: .leading, spacing: 9) {
                ScenePicture(setup: scenes[scene])
                VStack(alignment: .leading, spacing: 1) {
                    Text(scene.name).font(.system(size: scene == .study ? 17 : 15, weight: .semibold))
                    Text(status(scene)).font(.system(size: 13)).foregroundStyle(isOn ? Color(hex: 0x4B6066) : Theme.quiet).lineLimit(1)
                }
                .padding(.horizontal, 4)
            }
            .foregroundStyle(isOn ? .black : .white)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card(isOn ? .white : Theme.card)
        }
        .buttonStyle(HubButtonStyle())
        .disabled(scenes.opening != nil && scenes.opening != scene)
        .help(isOn ? "Click to end" : "")
        .accessibilityValue(status(scene))
        .accessibilityAddTraits(.isToggle)
        .hitTarget("scene.\(scene.rawValue)")
    }

    private func status(_ scene: WorkScene) -> String {
        if scenes.opening == scene { return "Opening…" }
        if scenes.failed == scene { return "Its apps aren’t on this Mac" }
        if scenes.active == scene { return "On. Click to end" }
        return scenes.detail(scene, timers: model.settings.showsSceneTimers)
    }
}

/// A little screen that shows where each window goes.
struct ScenePicture: View {
    let setup: SceneSetup

    var body: some View {
        GeometryReader { space in
            let area = CGRect(origin: .zero, size: space.size).insetBy(dx: 5, dy: 5)
            ForEach(Array(setup.windows.enumerated()), id: \.offset) { _, window in
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white)
                    .overlay { AppIcon(app: window.app).frame(width: 24, height: 24) }
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: area.width * window.frame.width - 3, height: area.height * window.frame.height - 3)
                    .offset(x: area.minX + area.width * window.frame.minX + 1.5, y: area.minY + area.height * window.frame.minY + 1.5)
            }
        }
        .background(Color(hex: 0x53B9C4), in: .rect(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// An app's own icon. Looking one up takes a moment, so each is kept.
struct AppIcon: View {
    let app: SceneApp
    private static var kept: [String: NSImage] = [:]

    var body: some View {
        if let icon = Self.icon(app) {
            Image(nsImage: icon).resizable().interpolation(.high)
        } else {
            Image(systemName: "questionmark.app.dashed").resizable().aspectRatio(contentMode: .fit).foregroundStyle(Color(hex: 0x5F7074))
        }
    }

    static func icon(_ app: SceneApp) -> NSImage? {
        if let icon = kept[app.bundleID] { return icon }
        guard let url = app.url else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        kept[app.bundleID] = icon
        return icon
    }
}

struct CommandView: View {
    @Bindable var model: HubModel
    @FocusState private var isFocused: Bool
    @Environment(\.isExample) private var isExample

    var body: some View {
        VStack(spacing: 8) {
            if isExample { exampleField } else { field }
            VStack(spacing: 2) {
                ForEach(Array(model.results.enumerated()), id: \.element) { index, command in
                    let isSelected = index == model.selection
                    Button { model.run(command) } label: {
                        HStack(spacing: 12) {
                            Theme.accent.frame(width: 20, height: 20).mask(Image(systemName: command.icon))
                            Text(command.title).lineLimit(1)
                            Spacer()
                            if let detail = command.detail { Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).lineLimit(1) }
                            if isSelected { Text("Return").font(.system(size: 13)).foregroundStyle(Theme.quiet) }
                        }
                        .font(.system(size: 15))
                        .padding(.horizontal, 14)
                        .frame(height: 41)
                        .card(isSelected ? Theme.card : .black, radius: 14)
                    }
                    .buttonStyle(HubButtonStyle())
                    .hitTarget("result.\(index)")
                }
                if let message { Text(message).font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.horizontal, 14).frame(height: 41).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        // Waits for the keyboard to arrive, both the first time and when ⌥N is pressed again.
        .task(id: model.focusCount) {
            guard !isExample else { return }
            isFocused = false
            try? await Task.sleep(for: .milliseconds(20))
            isFocused = true
        }
        .onChange(of: model.query) {
            // Saving clears the field, and that must not clear the message about it.
            if !model.query.isEmpty { model.actions.noteMessage = nil }
        }
        .onDisappear { model.actions.noteMessage = nil }
    }

    private var field: some View {
        TextField("Command", text: $model.query, prompt: Text(model.dock.canSeeDock ? "Try 25, note buy milk, or a window’s name" : "Try 25, note buy milk, or study").foregroundStyle(Theme.quiet))
            .textFieldStyle(.plain)
            .font(.system(size: 18))
            .focused($isFocused)
            .onSubmit { model.runSelected(); isFocused = true }
            .padding(.horizontal, 16)
            .frame(height: 46)
            .card(Theme.raised)
            .hitTarget("command.field")
    }

    private var exampleField: some View {
        HStack(spacing: 2) {
            Text(model.query)
            RoundedRectangle(cornerRadius: 1).fill(Theme.sun).frame(width: 2, height: 22)
            Spacer(minLength: 0)
        }
        .font(.system(size: 18))
        .padding(.horizontal, 16)
        .frame(height: 46)
        .card(Theme.raised)
    }

    private var message: String? {
        if let message = model.actions.noteMessage { return message }
        if model.query.lowercased().trimmingCharacters(in: .whitespaces) == "note" { return "Keep typing. Your words are saved in Notes." }
        return model.results.isEmpty ? "No match. Try a number of minutes, or note and some words." : nil
    }
}
