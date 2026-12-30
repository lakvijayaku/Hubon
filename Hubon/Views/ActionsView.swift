import SwiftUI

/// Three kinds of action, three shapes: the one you leave running, the switches, and the things you just press.
struct ActionsView: View {
    let model: HubModel

    var body: some View {
        HStack(spacing: 10) {
            KeepAwakeTile(actions: model.actions) { model.run(QuickAction.keepAwake) }.frame(width: 166)
            VStack(spacing: 0) {
                ForEach([QuickAction.darkMode, .hideIcons, .muteMic], id: \.self) { action in
                    SwitchRow(action: action, actions: model.actions) { model.run(action) }
                    if action != .muteMic { Hairline(inset: 52) }
                }
            }
            .padding(4)
            .background(Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { press(.screenshot); press(.pickColor) }
                GridRow { press(.downloads); press(.newNote) }
            }
            .frame(width: 194)
        }
        .animation(Motion.content, value: model.actions.on)
    }

    private func press(_ action: QuickAction) -> some View {
        Button { model.run(action) } label: {
            VStack(spacing: 8) {
                Image(systemName: action.icon).font(.system(size: 19, weight: .medium)).frame(height: 24)
                Text(action.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card()
        }
        .buttonStyle(HubButtonStyle())
        .hitTarget("action.\(action.rawValue)")
    }
}

private struct KeepAwakeTile: View {
    let actions: ActionsModel
    let action: () -> Void

    var body: some View {
        let isOn = actions.on.contains(.keepAwake)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 34, weight: .regular))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(isOn ? .black : Theme.accent)
                Spacer(minLength: 0)
                Text("Keep awake").font(.system(size: 17, weight: .semibold))
                Group {
                    if isOn, let since = actions.awakeSince {
                        Text("Since \(since, format: .dateTime.hour().minute())")
                    } else {
                        Text("Stops the screen from sleeping").lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.system(size: 13))
                .opacity(0.72)
            }
            .foregroundStyle(isOn ? .black : .white)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .card(isOn ? .white : Theme.card)
        }
        .buttonStyle(HubButtonStyle())
        .accessibilityLabel("Keep awake")
        .accessibilityValue(actions.status(.keepAwake))
        .accessibilityAddTraits(.isToggle)
        .hitTarget("action.keepAwake")
    }
}

private struct SwitchRow: View {
    let action: QuickAction
    let actions: ActionsModel
    let press: () -> Void

    var body: some View {
        let isOn = actions.on.contains(action), status = actions.status(action)
        Button(action: press) {
            HStack(spacing: 12) {
                Image(systemName: action.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? .black : .white)
                    .frame(width: 32, height: 32)
                    .background(isOn ? .white : Theme.control, in: .circle)
                Text(action.name).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 0)
                Text(status).font(.system(size: 13)).foregroundStyle(status == "Allow" ? Theme.accent : Theme.quiet).fixedSize()
            }
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card(radius: 12)
        }
        .buttonStyle(HubButtonStyle())
        .disabled(actions.unavailable.contains(action))
        .accessibilityLabel(action.name)
        .accessibilityValue(status)
        .accessibilityAddTraits(.isToggle)
        .hitTarget("action.\(action.rawValue)")
    }
}
