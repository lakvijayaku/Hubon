import SwiftUI

struct ClipsView: View {
    let model: HubModel
    private var clipboard: ClipboardModel { model.clipboard }

    var body: some View {
        if !model.settings.rememberCopies {
            ConnectPrompt(title: "Copied items are off", detail: "Turn them on to get back things you copied earlier.", button: "Turn on") {
                model.toggleSetting(.rememberCopies)
            }
        } else if clipboard.access != .allowed && clipboard.clips.isEmpty {
            ConnectPrompt(title: "Get back things you copied",
                          detail: clipboard.access == .notAsked
                              ? "macOS will ask first. Copied items stay in memory on this Mac."
                              : "In System Settings, set Notch Hub to Allow.",
                          button: clipboard.access == .notAsked ? "Connect" : "Open Settings") { clipboard.connect() }
        } else if clipboard.clips.isEmpty {
            VStack(spacing: 4) {
                Text("Nothing copied yet").font(.system(size: 17, weight: .semibold))
                Text("Copy something in any app and it shows up here.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 7) {
                        ForEach(clipboard.clips) { ClipRow(clip: $0, copied: clipboard.copiedID == $0.id, now: model.now) { clipboard.copy($0) } }
                    }
                    .animation(Motion.quick, value: clipboard.copiedID)
                }
                .limitsHover()
                .scrollIndicators(.automatic)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: 152)
                Spacer(minLength: 0)
                Text("Click to copy again. Passwords from password managers are never saved.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
        }
    }
}

struct ClipRow: View {
    let clip: Clip
    let copied: Bool
    let now: Date
    let action: (Clip) -> Void

    var body: some View {
        Button { action(clip) } label: {
            HStack(spacing: 10) {
                chip.frame(width: 28, height: 28).clipShape(.rect(cornerRadius: 8, style: .continuous))
                Text(clip.title).lineLimit(1)
                Spacer(minLength: 0)
                Text(copied ? "Copied" : clip.age(now: now)).font(.system(size: 12)).opacity(0.75).fixedSize()
            }
            .foregroundStyle(copied ? .black : .white)
            .padding(.leading, 9)
            .padding(.trailing, 14)
            .frame(height: 46)
            .card(copied ? .white : Theme.card, radius: 14)
        }
        .buttonStyle(HubButtonStyle())
        .hitTarget("clip.\(clip.title)")
    }

    @ViewBuilder private var chip: some View {
        if copied {
            icon("checkmark", .black)
        } else {
            switch clip.content {
            case .text: icon("textformat", Color(white: 0.28))
            case .link: icon("link", Color(red: 0.12, green: 0.44, blue: 0.61))
            case .color(let hex): Self.color(hex)
            case .image: icon("photo", Color(red: 0.77, green: 0.21, blue: 0.17))
            case .files: icon("doc", Color(red: 0.11, green: 0.42, blue: 0.34))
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

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ForEach(WorkScene.allCases, id: \.self) { scene in
                    let isOn = scenes.active == scene
                    Button { model.start(scene) } label: {
                        VStack(spacing: 9) {
                            ScenePicture(scene: scene)
                            HStack(alignment: .firstTextBaseline) {
                                Text(scene.name).font(.system(size: 15, weight: .semibold))
                                Spacer(minLength: 6)
                                Text(scenes.status(scene)).font(.system(size: 13)).opacity(0.8).lineLimit(1)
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
                    .hitTarget("scene.\(scene.rawValue)")
                }
            }
            if scenes.needsAccess {
                HStack {
                    Text("The apps opened. To arrange their windows, allow Accessibility.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    Spacer()
                    Pill(title: "Open Settings", look: .bright) { SystemSettings.open(.accessibility) }
                }
            }
        }
    }
}

struct ScenePicture: View {
    let scene: WorkScene

    var body: some View {
        GeometryReader { space in
            let area = CGRect(origin: .zero, size: space.size).insetBy(dx: 5, dy: 5)
            ForEach(Array(scene.windows.enumerated()), id: \.offset) { index, window in
                let (fill, ink) = look(window.app, index)
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(fill)
                    .overlay(alignment: .topLeading) {
                        Text(window.app).font(.system(size: 11, weight: .semibold)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 6).padding(.vertical, 4)
                    }
                    .frame(width: area.width * window.frame.width - 3, height: area.height * window.frame.height - 3)
                    .offset(x: area.minX + area.width * window.frame.minX + 1.5, y: area.minY + area.height * window.frame.minY + 1.5)
            }
        }
        .background(Color(red: 0.66, green: 0.80, blue: 0.83), in: .rect(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
    }

    private func look(_ app: String, _ index: Int) -> (Color, Color) {
        switch app {
        case "Xcode": (Color(red: 0.07, green: 0.25, blue: 0.29), .white)
        case "Terminal": (Theme.card, .white)
        case "Music": (Color(red: 0.91, green: 0.33, blue: 0.25), .black)
        case "Safari": (Color(red: 0.86, green: 0.91, blue: 0.94), .black)
        default: (.white, .black)
        }
    }
}

struct CommandView: View {
    @Bindable var model: HubModel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            TextField("Command", text: $model.query, prompt: Text(model.dock.canSeeDock ? "Try 25, note buy milk, or a window’s name" : "Try 25, note buy milk, or study").foregroundStyle(Theme.quiet))
                .textFieldStyle(.plain)
                .font(.system(size: 18))
                .focused($isFocused)
                .onSubmit { model.runSelected(); isFocused = true }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .card(Theme.raised)
                .hitTarget("command.field")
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
                        .card(isSelected ? Theme.raised : .black, radius: 12)
                    }
                    .buttonStyle(HubButtonStyle())
                    .hitTarget("result.\(index)")
                }
                if let message { Text(message).font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.horizontal, 14).frame(height: 41).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        // Waits for the keyboard to arrive, both the first time and when ⌥N is pressed again.
        .task(id: model.focusCount) {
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

    private var message: String? {
        if let message = model.actions.noteMessage { return message }
        if model.query.lowercased().trimmingCharacters(in: .whitespaces) == "note" { return "Keep typing. Your words are saved in Notes." }
        return model.results.isEmpty ? "No match. Try a number of minutes, or note and some words." : nil
    }
}
