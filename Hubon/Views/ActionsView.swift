import SwiftUI

/// Your favorite is the big button. The rest are quiet rows, in the order you chose.
struct ActionsView: View {
    let model: HubModel

    var body: some View {
        let chosen = model.settings.actions
        HStack(spacing: 12) {
            if let first = chosen.first {
                BigAction(action: first, actions: model.actions) { model.run(first) }
                    .frame(width: chosen.count > 1 ? 196 : nil)
                if chosen.count > 1 { rows(Array(chosen.dropFirst())) }
            } else {
                ConnectPrompt(title: "No actions yet", detail: "Pick the ones you want in the Hubon window.", button: "Choose actions") {
                    model.requestClose()
                    model.requestWindow(.actions)
                }
            }
        }
        .animation(Motion.content, value: model.actions.on)
    }

    private func rows(_ actions: [QuickAction]) -> some View {
        let perColumn = actions.count > 3 ? 3 : actions.count
        return HStack(spacing: 4) {
            ForEach(Array(stride(from: 0, to: actions.count, by: perColumn)), id: \.self) { start in
                VStack(spacing: 0) {
                    ForEach(start..<start + perColumn, id: \.self) { index in
                        if index > start { Hairline(inset: 12).opacity(index < actions.count ? 1 : 0) }
                        if index < actions.count {
                            ActionRow(action: actions[index], actions: model.actions) { model.run(actions[index]) }
                        } else { Color.clear }
                    }
                }
            }
        }
        .padding(4)
        .tray()
    }
}

private struct BigAction: View {
    let action: QuickAction
    let actions: ActionsModel
    let press: () -> Void

    var body: some View {
        let isOn = actions.on.contains(action)
        Button(action: press) {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: action.icon)
                    .symbolVariant(isOn ? .fill : .none)
                    .font(.system(size: 34, weight: .regular))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(isOn ? .black : Theme.accent)
                    .frame(height: 40)
                Spacer(minLength: 0)
                Text(action.name).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                Text(detail(isOn)).font(.system(size: 13)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(isOn ? Color(hex: 0x4B6066) : Theme.quiet)
            }
            .foregroundStyle(isOn ? .black : .white)
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .card(isOn ? .white : Theme.card)
        }
        .buttonStyle(HubButtonStyle())
        .disabled(actions.unavailable.contains(action))
        .accessibilityLabel(action.name)
        .accessibilityValue(actions.status(action))
        .accessibilityAddTraits(action.isSwitch ? .isToggle : [])
        .hitTarget("action.\(action.rawValue)")
    }

    private func detail(_ isOn: Bool) -> String {
        let status = actions.status(action)
        if status == "Allow" { return "Click again to allow it in System Settings" }
        if actions.unavailable.contains(action) { return status }
        if action == .keepAwake, isOn, let since = actions.awakeSince {
            return "On since \(since.formatted(date: .omitted, time: .shortened))"
        }
        return isOn ? "On" : action.hint
    }
}

private struct ActionRow: View {
    let action: QuickAction
    let actions: ActionsModel
    let press: () -> Void

    var body: some View {
        let isOn = actions.on.contains(action), status = actions.status(action)
        Button(action: press) {
            HStack(spacing: 10) {
                Image(systemName: action.icon).symbolVariant(isOn ? .fill : .none)
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(isOn ? Theme.accent : Theme.icon).frame(width: 20)
                Text(action.name).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Text(status).font(.system(size: 13)).foregroundStyle(isOn || status == "Allow" ? Theme.accent : Theme.quiet).fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card(radius: 14)
        }
        .buttonStyle(HubButtonStyle())
        .disabled(actions.unavailable.contains(action))
        .accessibilityLabel(action.name)
        .accessibilityValue(status)
        .accessibilityAddTraits(action.isSwitch ? .isToggle : [])
        .hitTarget("action.\(action.rawValue)")
    }
}
