import SwiftUI

/// Everything about Dock previews lives here: a picture that shows what each choice does, and the choices.
struct DockView: View {
    let dock: DockModel

    var body: some View {
        HStack(spacing: 14) {
            DockPicture(settings: dock.settings, isOn: dock.settings.isOn || !dock.isReady).frame(width: 286)
            if dock.isReady { choices } else { DockSetup(dock: dock) }
        }
        .animation(Motion.content, value: dock.isReady)
    }

    private var choices: some View {
        let settings = dock.settings
        return VStack(spacing: 0) {
            SettingRow(title: "Dock previews", detail: "Hover over an open app in the Dock", isOn: settings.isOn, id: "dock.on") { settings.isOn.toggle() }
            Hairline(inset: 12)
            Group {
                SettingRow(title: "Live video", detail: "Windows keep moving in the preview", isOn: settings.playsLive, id: "dock.live") { settings.playsLive.toggle() }
                Hairline(inset: 12)
                SettingRow(title: "Peek", detail: "Rest on a preview to see it full size", isOn: settings.peeks, id: "dock.peek") { settings.peeks.toggle() }
                Hairline(inset: 12)
                HStack(spacing: 0) {
                    Text("Preview size").fontWeight(.medium).opacity(settings.isOn ? 1 : 0.45)
                    Spacer()
                    ForEach(DockPreviewSettings.Size.allCases, id: \.self) { size in
                        let isPicked = settings.size == size
                        Button { settings.size = size } label: {
                            Text(size.rawValue).font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(isPicked ? .black : .white)
                                .frame(width: 38, height: 28)
                                .background(LitFill(color: isPicked ? .white : Theme.card, shape: .rect(cornerRadius: 9, style: .continuous)))
                                .contentShape(.rect)
                        }
                        .buttonStyle(HubButtonStyle())
                        .accessibilityLabel(size.name)
                        .accessibilityAddTraits(isPicked ? .isSelected : [])
                        .hitTarget("dock.size.\(size.rawValue)")
                    }
                }
                .padding(.leading, 10)
                .padding(.trailing, 10)
                .frame(maxHeight: .infinity)
            }
            .disabled(!settings.isOn)
        }
        .padding(4)
        .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
    }
}

/// The two switches macOS asks for, right here in the notch.
private struct DockSetup: View {
    let dock: DockModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 17, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
            .lineLimit(1)
            .padding(.leading, 2)
            step("Accessibility", "Sees the Dock, switches windows", isOn: dock.canSeeDock, .accessibility)
            step("Screen Recording", "Draws the previews, saves nothing", isOn: dock.canSeeWindows, .screenRecording)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: String { dock.canSeeDock || dock.canSeeWindows ? "One switch to go" : "Two switches to turn on" }
    private var detail: String {
        "macOS asks before an app can see the Dock."
    }

    private func step(_ title: String, _ detail: String, isOn: Bool, _ permission: DockModel.Permission) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if isOn {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Theme.accent).padding(.trailing, 4)
                    .accessibilityLabel("On")
            } else if permission == .screenRecording, dock.asked.contains(permission) {
                // macOS hands this one over only when an app starts.
                Pill(title: "Reopen", look: .bright) { DockModel.relaunch() }
            } else {
                Pill(title: "Turn on", look: .bright) { dock.turnOn(permission) }
                    .accessibilityLabel("Turn on \(title)")
                    .hitTarget("dock.turnOn.\(title)")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(maxHeight: .infinity)
        .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
    }
}

/// A small desktop with a Dock and a preview box. It changes with every choice, so you see what you get.
struct DockPicture: View {
    let settings: DockPreviewSettings
    let isOn: Bool

    private static let icons: [NSImage] = ["com.apple.finder", "com.apple.Safari", "com.apple.MobileSMS", "com.apple.Notes", "com.apple.Music"].compactMap {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    private var thumb: CGFloat {
        switch settings.size {
        case .small: 32
        case .medium: 42
        case .large: 54
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear.overlay { Seascape().frame(width: 286, height: 286) }
            Color.black.opacity(!isOn ? 0.45 : settings.peeks ? 0.32 : 0)
            // Peek: the window you rest on, at full size behind the box.
            MiniWindow(tint: .orange, isLive: settings.playsLive)
                .frame(width: 206, height: 138)
                .opacity(isOn && settings.peeks ? 1 : 0)
                .scaleEffect(isOn && settings.peeks ? 1 : 0.94)
                .padding(.bottom, 34)
            HStack(spacing: 5) {
                ForEach(Array(Self.icons.enumerated()), id: \.offset) { index, icon in
                    let isPointed = isOn && index == 1
                    Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                        .scaleEffect(isPointed ? 1.22 : 1, anchor: .bottom)
                        .padding(.horizontal, isPointed ? 2 : 0)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.white.opacity(0.34), in: .rect(cornerRadius: 9, style: .continuous))
            .padding(.bottom, 6)
            box
                .scaleEffect(isOn ? 1 : 0.86, anchor: .bottom)
                .opacity(isOn ? 1 : 0)
                .offset(x: -28)
                .padding(.bottom, 48)
        }
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .animation(Motion.open, value: isOn)
        .animation(Motion.open, value: settings.peeks)
        .animation(Motion.open, value: settings.size)
        .animation(Motion.quick, value: settings.playsLive)
        .allowsHitTesting(false)    // clipping hides the parts outside, but they would still catch clicks
        .accessibilityHidden(true)
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if Self.icons.count > 1 { Image(nsImage: Self.icons[1]).resizable().frame(width: 11, height: 11) }
                Text("Safari").font(.system(size: 8.5, weight: .semibold))
            }
            HStack(spacing: 5) {
                MiniWindow(tint: .orange, isLive: settings.playsLive).frame(width: thumb * 1.5, height: thumb)
                MiniWindow(tint: Theme.accent, isLive: false).frame(width: thumb * 1.5, height: thumb)
            }
        }
        .padding(7)
        .background(.black, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .bottom) {
            Rectangle().fill(.black).frame(width: 8, height: 8).rotationEffect(.degrees(45)).offset(y: 3)
        }
    }
}

/// A tiny window playing a tiny video.
private struct MiniWindow: View {
    let tint: Color
    let isLive: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 3, height: 3) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(height: 8)
            .background(Color(white: 0.86))
            LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .background(.white)
                .overlay {
                    Image(systemName: isLive ? "play.fill" : "photo").font(.system(size: 13)).foregroundStyle(.white.opacity(0.95))
                }
        }
        .clipShape(.rect(cornerRadius: 5, style: .continuous))
    }
}
