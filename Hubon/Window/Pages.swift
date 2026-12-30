import SwiftUI
import UniformTypeIdentifiers

// MARK: Notch

struct NotchPage: View {
    @Bindable var settings: HubSettings
    let state: WindowState

    var body: some View {
        Columns {
            Title("When it’s closed").padding(.bottom, 18)
            VStack(alignment: .leading, spacing: 14) {
                side("Left side", settings.left, "left") { settings.left = $0 }
                side("Right side", settings.right, "right") { settings.right = $0 }
                Note("Each side only shows up while there’s something to show. Otherwise it’s just your notch.")
            }
        } right: {
            Title("When it opens").padding(.bottom, 18)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Open it with").fontWeight(.medium)
                    Segments(options: [(true, "Resting my mouse"), (false, "A click")], selection: settings.opensOnHover, id: "hover") { settings.opensOnHover = $0 }
                }
                VStack(spacing: 6) {
                    SliderRow(name: "Wait first", value: $settings.wait, range: HubSettings.waits, step: 0.05, shown: settings.wait.formatted(.number.precision(.fractionLength(2))) + " s")
                        .disabled(!settings.opensOnHover)
                        .opacity(settings.opensOnHover ? 1 : 0.45)
                    SliderRow(name: "Width", value: open($settings.width), range: HubSettings.widths, step: 10, shown: "\(Int(settings.width)) pt")
                    SliderRow(name: "Corners", value: open($settings.corners), range: HubSettings.corners, step: 1, shown: "\(Int(settings.corners)) pt")
                }
            }
        }
    }

    /// Changing how the open notch looks opens the one above, so you can see it.
    private func open(_ value: Binding<Double>) -> Binding<Double> {
        Binding { value.wrappedValue } set: { value.wrappedValue = $0; state.showsOpenNotch = true }
    }

    private func side(_ name: String, _ item: SideItem, _ id: String, pick: @escaping (SideItem) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).fontWeight(.medium)
            Segments(options: SideItem.allCases.map { ($0, $0.name) }, selection: item, id: id) { pick($0); state.showsOpenNotch = false }
        }
    }
}

struct SliderRow: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let shown: String
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 14) {
            Text(name).fontWeight(.medium).frame(width: 78, alignment: .leading)
            // The steps are rounded here, because a stepped Slider draws a row of dots under itself.
            Slider(value: Binding { value } set: { new in
                let rounded = min(max((new / step).rounded() * step, range.lowerBound), range.upperBound)
                if abs(rounded - value) > 0.0001 { value = rounded }
            }, in: range) { Text(name) }
                .labelsHidden()
                .accessibilityValue(shown)
            Text(shown).foregroundStyle(palette.quiet).monospacedDigit().frame(width: 56, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }
}

// MARK: Tools

struct ToolsPage: View {
    let model: HubModel
    @Bindable var state: WindowState
    @Environment(\.palette) private var palette
    private var settings: HubSettings { model.settings }

    var body: some View {
        Columns(ratio: 1.1) {
            Title("Tools in your notch").padding(.bottom, 12)
            VStack(spacing: 2) { ForEach(settings.toolOrder, id: \.self) { row($0) } }
                .animation(Motion.content, value: settings.toolOrder)
            if settings.tools.count == 1 { Note("One tool always stays on.").padding(.top, 8).padding(.leading, 16) }
        } right: {
            Title(state.tool.name).padding(.bottom, 8)
            options
        }
    }

    private func row(_ tool: HubTab) -> some View {
        let isOn = settings.isOn(tool), isPicked = state.tool == tool
        return HStack(spacing: 4) {
            Button { state.tool = tool } label: {
                HStack(spacing: 12) {
                    Image(systemName: tool.icon).font(.system(size: 15, weight: .medium)).foregroundStyle(palette.quiet).frame(width: 20)
                    Text(tool.name).fontWeight(.medium).opacity(isOn ? 1 : 0.62)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
            }
            .buttonStyle(WindowButtonStyle(radius: 14, lights: !isPicked))
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .hitTarget("w.tool.\(tool.rawValue)")
            if tool != settings.toolOrder.first {
                WindowIconButton(icon: "chevron.up", label: "Move \(tool.name) earlier", id: "up.\(tool.rawValue)") { settings.moveUp(tool) }
            }
            Button { settings.toggle(tool) } label: { WindowSwitch(isOn: isOn).padding(8) }
                .buttonStyle(WindowButtonStyle(radius: 20, lights: false))
                .disabled(isOn && !settings.canTurnOff(tool))
                .accessibilityLabel(tool.name)
                .accessibilityValue(isOn ? "On" : "Off")
                .accessibilityAddTraits(.isToggle)
                .hitTarget("w.toggle.\(tool.rawValue)")
        }
        .padding(.trailing, 6)
        .background(isPicked ? palette.picked : .clear, in: .rect(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var options: some View {
        @Bindable var settings = settings
        switch state.tool {
        case .home:
            part(.player, "Player", "Music, YouTube, movies")
            part(.event, "Next event", "From Calendar")
            part(.timer, "Timer", "Turns coral while it runs", isLast: true)
        case .shelf:
            SwitchRow(title: "Keep files after restart", note: "They stay until you take them off", isOn: settings.keepsFiles, id: "keepFiles") { settings.keepsFiles.toggle() }
            SwitchRow(title: "Open when I drag a file up", note: "The notch grows to catch it", isOn: settings.catchesFiles, id: "catchFiles", isLast: true) { settings.catchesFiles.toggle() }
        case .clips:
            if model.clipboard.access != .allowed {
                StatusRow(title: "See what you copy", note: model.clipboard.access == .notAsked ? "macOS asks first" : "Set Hubon to Allow in System Settings", id: "clips", isAllowed: false) { model.clipboard.connect() }
            }
            SwitchRow(title: "Forget at the end of the day", note: "Clips are never saved to disk", isOn: settings.forgetsDaily, id: "forget") { settings.forgetsDaily.toggle() }
            Note("What password apps mark as private is always skipped.").padding(.top, 14)
        case .actions:
            SwitchRow(title: "Ask before emptying the Trash", note: "Because you can’t undo it", isOn: settings.asksFirst, id: "ask", isLast: true) { settings.asksFirst.toggle() }
            WindowPill(title: "Choose your actions", id: "goActions") { state.page = .actions }.padding(.top, 14)
        case .scenes:
            SwitchRow(title: "Show timers on the button", note: timerNote, isOn: settings.showsSceneTimers, id: "sceneTimers", isLast: true) { settings.showsSceneTimers.toggle() }
            WindowPill(title: "Set up your scenes", id: "goScenes") { state.page = .scenes }.padding(.top, 14)
        case .command: EmptyView()
        }
    }

    private var timerNote: String {
        let names = WorkScene.allCases.filter { model.scenes[$0].startsTimer }.map(\.name)
        return names.isEmpty ? "None of your scenes starts one yet" : names.formatted(.list(type: .and)) + (names.count == 1 ? " says 25 min" : " say 25 min")
    }

    private func part(_ part: HubSettings.HomePart, _ title: String, _ note: String, isLast: Bool = false) -> some View {
        let isOn = settings.homeParts.contains(part)
        return SwitchRow(title: title, note: note, isOn: isOn, id: "home.\(part)", isLast: isLast) { settings.toggle(part) }
            .disabled(isOn && !settings.canTurnOff(part))
    }
}

/// A permission: either allowed, or a button that asks for it.
struct StatusRow: View {
    let title: String
    let note: String
    let id: String
    let isAllowed: Bool
    var button = "Allow"
    var isLast = false
    let allow: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 16) {
            RowText(title: title, note: note)
            Spacer(minLength: 0)
            if isAllowed {
                Label("Allowed", systemImage: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.tide)
                    .labelStyle(.titleAndIcon).fixedSize().transition(.opacity)
            } else {
                WindowPill(title: button, look: .tide, id: "allow.\(id)", action: allow).fixedSize().accessibilityLabel("\(button): \(title)").transition(.opacity)
            }
        }
        .frame(minHeight: 66)
        .overlay(alignment: .bottom) { if !isLast { palette.line.frame(height: 1) } }
        .animation(Motion.content, value: isAllowed)
    }
}

// MARK: Actions

struct ActionsPage: View {
    let settings: HubSettings
    @Environment(\.palette) private var palette

    var body: some View {
        Columns {
            Title("In your notch").padding(.bottom, 12)
            VStack(spacing: 2) { ForEach(settings.actions, id: \.self) { row($0) } }
            if settings.actions.isEmpty { Note("Nothing here yet. Add your favorite and it becomes the big button.") }
        } right: {
            Title("Add another").padding(.bottom, 14)
            Flow {
                ForEach(settings.unusedActions, id: \.self) { action in
                    WindowPill(title: action.name, icon: "plus", id: "add.\(action.rawValue)") { settings.add(action) }
                        .disabled(settings.roomForActions == 0)
                }
            }
            Note((settings.roomForActions > 0 ? "Room for \(settings.roomForActions) more." : "Seven fit, so take one out first.")
                + " The first one becomes the big button, so put your favorite there.").padding(.top, 16)
        }
        .animation(Motion.content, value: settings.actions)
    }

    private func row(_ action: QuickAction) -> some View {
        let isFirst = settings.actions.first == action
        return HStack(spacing: 4) {
            Image(systemName: action.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(palette.quiet).frame(width: 20)
            Text(action.name).fontWeight(.medium).lineLimit(1).padding(.leading, 8)
            Spacer(minLength: 4)
            if isFirst {
                Text("Big button").font(.system(size: 13)).foregroundStyle(palette.quiet).padding(.horizontal, 8)
            } else {
                Button { settings.makeBig(action) } label: {
                    Text("Make big").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.tide).padding(.horizontal, 8).frame(height: 32)
                }
                .buttonStyle(WindowButtonStyle(radius: 10))
                .accessibilityLabel("Make \(action.name) the big button")
                .hitTarget("w.big.\(action.rawValue)")
            }
            WindowIconButton(icon: "minus", label: "Remove \(action.name)", id: "remove.\(action.rawValue)") { settings.remove(action) }
        }
        .padding(.leading, 14)
        .frame(height: 38)
        .background(isFirst ? palette.picked : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        .transition(.opacity)
    }
}

// MARK: Dock

struct DockPage: View {
    let dock: DockModel

    var body: some View {
        let settings = dock.settings
        Columns {
            Title("Dock previews").padding(.bottom, 8)
            if !dock.canSeeDock {
                StatusRow(title: "Accessibility", note: "Needed to see which app you point at", id: "accessibility", isAllowed: false) { dock.turnOn(.accessibility) }
            }
            if !dock.canSeeWindows { RecordingRow(dock: dock, note: "Needed to draw the pictures. Nothing is saved") }
            SwitchRow(title: "Show previews", note: "Hover over an open app in the Dock", isOn: settings.isOn, id: "dock.on") { settings.isOn.toggle() }
            Group {
                SwitchRow(title: "Live video", note: "Windows keep moving in the preview", isOn: settings.playsLive, id: "dock.live") { settings.playsLive.toggle() }
                SwitchRow(title: "Peek", note: "Rest on a preview to see it full size", isOn: settings.peeks, id: "dock.peek", isLast: true) { settings.peeks.toggle() }
            }
            .disabled(!settings.isOn)
        } right: {
            Title("Preview size").padding(.bottom, 18)
            Segments(options: DockPreviewSettings.Size.allCases.map { ($0, $0.name) }, selection: settings.size, id: "dock.size") { settings.size = $0 }
                .disabled(!settings.isOn)
            Note("Previews sit above the app’s name, and move out of the way when you right-click.").padding(.top, 14)
        }
    }
}

/// macOS hands this one over only when an app starts, so after asking, the button restarts Hubon.
struct RecordingRow: View {
    let dock: DockModel
    let note: String
    var isLast = false

    var body: some View {
        let asked = dock.asked.contains(.screenRecording)
        StatusRow(title: "Screen Recording", note: asked && !dock.canSeeWindows ? "Turned it on? Then reopen Hubon" : note, id: "recording",
                  isAllowed: dock.canSeeWindows, button: asked ? "Reopen" : "Allow", isLast: isLast) {
            if asked { DockModel.relaunch() } else { dock.turnOn(.screenRecording) }
        }
    }
}

// MARK: Commands

struct CommandsPage: View {
    let model: HubModel
    @Bindable var state: WindowState
    @Environment(\.palette) private var palette

    var body: some View {
        Columns(ratio: 1.35) {
            Title("Type this, get that").padding(.bottom, 12)
            VStack(spacing: 4) {
                ForEach(Array(Example.commands.enumerated()), id: \.offset) { index, command in
                    let isOn = state.example == index
                    Button { state.example = index } label: {
                        HStack(spacing: 0) {
                            Text(command.typed).fontWeight(.semibold).frame(width: 150, alignment: .leading)
                            Text(command.does).foregroundStyle(palette.quiet)
                            Spacer(minLength: 0)
                        }
                        .lineLimit(1)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .background(isOn ? palette.picked : .clear, in: .rect(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(WindowButtonStyle(radius: 14, lights: !isOn))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .hitTarget("w.example.\(index)")
                }
            }
        } right: {
            Title("Shortcut").padding(.bottom, 18)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ForEach(model.settings.shortcut.keys, id: \.self) { key in
                        Text(key).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 16).frame(minWidth: 56).frame(height: 56)
                            .background {
                                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.line).offset(y: 3)
                                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.window)
                                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.line)
                            }
                    }
                }
                .opacity(state.isRecording ? 0.45 : 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Shortcut: \(model.settings.shortcut.label)")
                WindowPill(title: state.isRecording ? "Press your new keys…" : "Change it", look: state.isRecording ? .tide : .quiet, id: "record") {
                    state.startRecording()
                }
                if let note = state.recordNote {
                    Note(note)
                } else if state.isRecording {
                    Note("Press Esc to keep the old ones.")
                } else if !model.hotKeyWorks {
                    Note("Another app is using these keys, so they don’t open Hubon. Pick others.")
                } else {
                    Note("Works in every app, and opens Hubon on Macs without a notch.")
                }
            }
        }
    }
}

// MARK: Scenes

struct ScenesPage: View {
    let model: HubModel
    @Bindable var state: WindowState
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var setup: SceneSetup { model.scenes[state.scene] }
    private func change(_ edit: (inout SceneSetup) -> Void) {
        var new = setup
        edit(&new)
        model.scenes[state.scene] = new
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 20) {
                Title(state.scene.name, size: 34)
                Spacer(minLength: 0)
                Segments(options: WorkScene.allCases.map { ($0, $0.name) }, selection: state.scene, id: "scene") { state.scene = $0 }.frame(width: 290)
            }
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 16) {
                    desk
                    Segments(options: SceneLayout.allCases.map { ($0, $0.name) }, selection: setup.layout, id: "layout") { pick in change { $0.layout = pick } }
                    apps
                }
                .frame(maxWidth: 620)
                VStack(alignment: .leading, spacing: 4) {
                    Text("When it starts").font(.system(size: 17, weight: .semibold)).padding(.bottom, 4)
                    SwitchRow(title: "25 minute timer", isOn: setup.startsTimer, id: "scene.timer") { change { $0.startsTimer.toggle() } }
                    SwitchRow(title: "Hide desktop icons", note: "They come back when it ends", isOn: setup.hidesIcons, id: "scene.icons") { change { $0.hidesIcons.toggle() } }
                    Spacer(minLength: 20)
                    start
                }
                .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 26, leading: 36, bottom: 28, trailing: 36))
    }

    @ViewBuilder private var start: some View {
        let scenes = model.scenes, isOn = scenes.active == state.scene, isOpening = scenes.opening == state.scene
        if scenes.needsAccess, isOn {
            Note("The apps opened, but Hubon needs Accessibility to arrange them.").padding(.bottom, 8)
            WindowPill(title: "Allow Accessibility", look: .tide, fill: true, id: "scene.allow") { model.dock.turnOn(.accessibility) }.padding(.bottom, 8)
        }
        if scenes.failed == state.scene { Note("None of these apps is on this Mac. Pick others.").padding(.bottom, 8) }
        WindowPill(title: isOpening ? "Opening…" : isOn ? "End \(state.scene.name)" : "Start \(state.scene.name)", look: .sun, fill: true, id: "scene.start") {
            model.toggle(state.scene)
        }
        .disabled(scenes.opening != nil)
    }

    /// Your screen, with a window for each app. Click one to change what opens there.
    private var desk: some View {
        GeometryReader { space in
            let inner = CGRect(x: 0, y: 24, width: space.size.width, height: space.size.height - 30).insetBy(dx: 8, dy: 0)
            ZStack(alignment: .topLeading) {
                DeskPicture()
                ForEach(Array(setup.windows.enumerated()), id: \.offset) { index, window in
                    let frame = window.frame, isPicked = state.spot == index
                    Button { state.spot = index } label: { SceneWindowPicture(app: window.app, isPicked: isPicked) }
                        .buttonStyle(WindowButtonStyle(radius: 12, lights: false))
                        .frame(width: inner.width * frame.width - 8, height: inner.height * frame.height - 8)
                        .hitTarget("w.spot.\(index)")
                        .offset(x: inner.minX + inner.width * frame.minX + 4, y: inner.minY + inner.height * frame.minY + 4)
                        .accessibilityLabel("\(window.app.name), in \(setup.layout.place(index, of: setup.apps.count))")
                        .accessibilityAddTraits(isPicked ? .isSelected : [])
                }
            }
        }
        .aspectRatio(564 / 340, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .padding(8)
        .background(palette.bezel, in: .rect(cornerRadius: 22, style: .continuous))
        .animation(reduceMotion ? nil : Motion.glide, value: setup)
        .animation(reduceMotion ? nil : Motion.quick, value: state.spot)
    }

    private var apps: some View {
        let spot = min(state.spot, setup.apps.count - 1), current = setup.apps[spot]
        let choices = SceneApp.suggestions.filter(\.isInstalled) + setup.apps.filter { !SceneApp.suggestions.contains($0) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("What opens in \(setup.layout.place(spot, of: setup.apps.count))").font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 0)
                if setup.apps.count > 1 {
                    link("Take it out", "scene.remove") { change { $0.apps.remove(at: spot) }; state.spot = 0 }
                }
                if setup.apps.count < SceneSetup.mostApps, let next = choices.first(where: { !setup.apps.contains($0) }) {
                    link("Add an app", "scene.add") { change { $0.apps.append(next) }; state.spot = setup.apps.count - 1 }
                }
            }
            Flow(spacing: 8) {
                ForEach(choices) { app in
                    let isOn = app == current
                    Button { change { $0.put(app, at: spot) } } label: {
                        HStack(spacing: 7) {
                            AppIcon(app: app).frame(width: 20, height: 20)
                            Text(app.name).font(.system(size: 14, weight: isOn ? .semibold : .medium))
                        }
                        .foregroundStyle(isOn ? palette.onTide : palette.ink)
                        .padding(.leading, 10).padding(.trailing, 14).frame(height: 38)
                        .background(isOn ? palette.tide : palette.field, in: .capsule)
                    }
                    .buttonStyle(WindowButtonStyle(radius: 19, lights: !isOn))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .hitTarget("w.app.\(app.name)")
                }
                Button { chooseApp(for: spot) } label: {
                    Text("Other…").font(.system(size: 14, weight: .medium)).padding(.horizontal, 14).frame(height: 38).background(palette.field, in: .capsule)
                }
                .buttonStyle(WindowButtonStyle(radius: 19))
                .hitTarget("w.app.other")
            }
        }
    }

    private func link(_ title: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.tide).padding(.horizontal, 8).frame(height: 30)
        }
        .buttonStyle(WindowButtonStyle(radius: 10))
        .hitTarget("w.\(id)")
    }

    private func chooseApp(for spot: Int) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Choose"
        panel.message = "Pick the app that opens in \(setup.layout.place(spot, of: setup.apps.count))."
        let scene = state.scene
        let done: (NSApplication.ModalResponse) -> Void = { answer in
            guard answer == .OK, let url = panel.url, let app = SceneApp(url: url) else { return }
            model.scenes[scene].put(app, at: spot)
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { done(panel.runModal()) }
    }
}

private struct DeskPicture: View {
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { space in
            let width = space.size.width, middle = width / 2
            palette.deskSky
            Circle().fill(palette.deskGlow).frame(width: 500, height: 500).position(x: middle, y: 16)
            Circle().fill(Color(hex: 0xF05133)).frame(width: 140, height: 140).position(x: middle, y: 30)
            Path { path in
                let bottom = space.size.height
                path.move(to: CGPoint(x: 0, y: bottom * 0.67))
                path.addCurve(to: CGPoint(x: width * 0.53, y: bottom * 0.715), control1: CGPoint(x: width * 0.2, y: bottom * 0.56), control2: CGPoint(x: width * 0.355, y: bottom * 0.66))
                path.addCurve(to: CGPoint(x: width, y: bottom * 0.65), control1: CGPoint(x: width * 0.705, y: bottom * 0.77), control2: CGPoint(x: width * 0.85, y: bottom * 0.78))
                path.addLine(to: CGPoint(x: width, y: bottom))
                path.addLine(to: CGPoint(x: 0, y: bottom))
            }
            .fill(palette.nearWave)
            UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8).fill(palette.bezel).frame(width: 92, height: 16).position(x: middle, y: 8)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SceneWindowPicture: View {
    let app: SceneApp
    let isPicked: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) { ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(hex: 0x0A1A1E).opacity(0.28)).frame(width: 8, height: 8) } }
            Spacer(minLength: 4)
            AppIcon(app: app).frame(maxWidth: 56, maxHeight: 56).aspectRatio(1, contentMode: .fit)
            Spacer(minLength: 4)
            Text(app.name).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            if !app.isInstalled { Text("Not on this Mac").font(.system(size: 13)).lineLimit(1) }
        }
        .foregroundStyle(Color(hex: 0x0A1A1E))
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {       // the shadow belongs to the window only, not to the words on it
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isPicked ? .white : Color(hex: 0xE8F9FB))
                .shadow(color: Color(hex: 0x001A1D).opacity(0.3), radius: 10, y: 6)
        }
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).inset(by: -2).stroke(palette.tide, lineWidth: 4).opacity(isPicked ? 1 : 0) }
    }
}

// MARK: General

struct GeneralPage: View {
    let model: HubModel
    @Bindable var state: WindowState
    @Environment(\.palette) private var palette

    var body: some View {
        @Bindable var settings = model.settings
        Columns(ratio: 1.25) {
            Title("What Hubon can use", size: 34)
            Text("All optional. Each one is only for the thing written under it.").foregroundStyle(palette.quiet).padding(.top, 6).padding(.bottom, 12)
            StatusRow(title: "Accessibility", note: "See the Dock, move windows, set up Scenes", id: "accessibility", isAllowed: model.dock.canSeeDock) { model.dock.turnOn(.accessibility) }
            RecordingRow(dock: model.dock, note: "Draw the live pictures in Dock previews")
            StatusRow(title: "Calendar", note: "Show your next event", id: "calendar", isAllowed: model.calendar.access == .granted) { model.calendar.connect() }
            StatusRow(title: "Automation", note: "Switch dark mode, save to Notes, empty the Trash", id: "automation", isAllowed: state.automation == .allowed, isLast: true) { askAutomation() }
            Note("Hubon never goes online. No account, no tracking, and window pictures are never saved.").padding(.top, 14)
        } right: {
            Text("Look").font(.system(size: 17, weight: .semibold)).padding(.bottom, 14).padding(.top, 8)
            Segments(options: Look.allCases.map { ($0, $0.name) }, selection: settings.look, id: "look") { settings.look = $0 }.padding(.bottom, 10)
            SwitchRow(title: "Open at login", note: "Starts with your Mac", isOn: settings.opensAtLogin, id: "login") { settings.toggleLogin() }
            SwitchRow(title: "Show in the menu bar", note: "A small sun that opens this window", isOn: settings.showsMenuBarIcon, id: "menuBar") { settings.showsMenuBarIcon.toggle() }
            if !settings.showsMenuBarIcon { Note("To come back here, open Hubon again or use the gear in the notch.").padding(.top, 10) }
            HStack(spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Title("Hubon", size: 26)
                    Text("Version \(Self.version). Free and open source").font(.system(size: 14)).foregroundStyle(palette.quiet)
                    Link("See the code on GitHub", destination: URL(string: "https://github.com/lakvijayaku/Hubon")!)
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(palette.tide)
                }
            }
            .padding(.top, 44)
        }
        .task {
            while !Task.isCancelled {
                state.automation = await Automation.check()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    private func askAutomation() {
        guard state.automation != .denied else { return SystemSettings.open(.automation) }     // macOS asks only once
        Task { state.automation = await Automation.ask() }
    }
}
