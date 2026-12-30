import SwiftUI

/// Left: small pictures of what each choice looks like. Right: plain switches.
struct SettingsView: View {
    let model: HubModel

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            section("When closed, show") {
                HStack(spacing: 10) {
                    ForEach([HubSettings.Key.showMusic, .showTimer, .showEvent], id: \.self) { key in
                        NotchChoice(key: key, isOn: model.settings[key]) { model.toggleSetting(key) }
                    }
                }
            }
            .frame(width: 356)
            section("General") {
                VStack(spacing: 0) {
                    row(.openOnHover, model.hotKeyWorks ? "⌥N always works" : "Use the menu bar icon")
                    Hairline(inset: 12)
                    row(.openAtLogin, "Starts with your Mac")
                    Hairline(inset: 12)
                    row(.rememberCopies, "Never saved to disk")
                }
                .padding(4)
                .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.leading, 2)
            content().frame(maxHeight: .infinity)
        }
    }

    private func row(_ key: HubSettings.Key, _ detail: String) -> some View {
        SettingRow(title: key.name, detail: detail, isOn: model.settings[key], id: "setting.\(key.rawValue)") { model.toggleSetting(key) }
    }
}

struct HubSwitch: View {
    let isOn: Bool

    var body: some View {
        Capsule().fill(isOn ? Theme.accent : Color(white: 0.28)).frame(width: 40, height: 24)
            .overlay { Circle().fill(isOn ? .black : .white).frame(width: 20, height: 20).offset(x: isOn ? 8 : -8) }
            .animation(Motion.glide, value: isOn)
    }
}

/// A little desktop with a little notch. Turning it on grows the notch, just like the real one.
private struct NotchChoice: View {
    let key: HubSettings.Key
    let isOn: Bool
    let action: () -> Void

    private var title: String {
        switch key {
        case .showMusic: "Player"
        case .showTimer: "Timer"
        default: "Events"
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    // Square, then cropped, so the sun stays round.
                    Color.clear.overlay { Seascape().frame(width: 124, height: 124) }
                    Color.black.opacity(isOn ? 0 : 0.45)
                    NotchShape(size: CGSize(width: isOn ? 92 : 44, height: 17), radius: 6, shoulder: 3).fill(.black)
                    HStack(spacing: 0) {
                        leading
                        Spacer(minLength: 0)
                        trailing
                    }
                    .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .frame(width: 80, height: 17)
                    .opacity(isOn ? 1 : 0)
                }
                .clipShape(.rect(cornerRadius: 11, style: .continuous))
                .allowsHitTesting(false)    // clipping alone doesn't stop the hidden parts from catching clicks
                .padding(5)
                HStack(spacing: 6) {
                    Text(title).fontWeight(.medium)
                    Spacer(minLength: 0)
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(isOn ? Theme.accent : Theme.quiet)
                        .contentTransition(.symbolEffect(.replace))
                }
                .padding(.leading, 11)
                .padding(.trailing, 9)
                .padding(.top, 2)
                .padding(.bottom, 9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card()
            .animation(Motion.open, value: isOn)
        }
        .buttonStyle(HubButtonStyle())
        .accessibilityLabel(key.name)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .hitTarget("setting.\(key.rawValue)")
    }

    @ViewBuilder private var leading: some View {
        switch key {
        case .showMusic: LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
            .frame(width: 11, height: 11).clipShape(.rect(cornerRadius: 3))
        case .showTimer: Circle().trim(from: 0, to: 0.7).stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .rotationEffect(.degrees(-90)).frame(width: 8, height: 8)
        default: Image(systemName: "calendar")
        }
    }

    @ViewBuilder private var trailing: some View {
        switch key {
        case .showMusic:
            HStack(spacing: 1.5) {
                ForEach([4.0, 8, 6, 3], id: \.self) { Capsule().frame(width: 1.5, height: $0) }
            }
        case .showTimer: Text("24:51").fixedSize()
        default: Text("5 min").fixedSize()
        }
    }
}
