import SwiftUI

/// A row with a switch, used wherever the notch has something to turn on or off.
struct SettingRow: View {
    let title: String
    let detail: String
    let isOn: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                HubSwitch(isOn: isOn)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card(radius: 12)
        }
        .buttonStyle(HubButtonStyle())
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .hitTarget(id)
    }
}
