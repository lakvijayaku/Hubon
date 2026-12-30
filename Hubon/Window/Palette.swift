import CoreText
import SwiftUI

/// The colors of the Hubon window. Tide means "you chose this". Sun means "happening now", or the one main button.
struct Palette {
    var window, side, field, line, ink, quiet, tide, onTide, picked, raised, off, sun: Color
    var skyTop, skyBottom, nearWave, frontWave, bezel, deskSky, deskGlow: Color
    var glow: (Double, Double)
    let onSun = Color(hex: 0x0A1A1E)

    static let day = Palette(window: Color(hex: 0xFFFFFF), side: Color(hex: 0xEFF4F5), field: Color(hex: 0xE6EDEE), line: Color(hex: 0xD5DFE1),
                             ink: Color(hex: 0x0A1A1E), quiet: Color(hex: 0x4B6066), tide: Color(hex: 0x00747E), onTide: .white,
                             picked: Color(hex: 0xD3EFF2), raised: .white, off: Color(hex: 0x839296), sun: Color(hex: 0xF05133),
                             skyTop: Color(hex: 0x2CA0AC), skyBottom: Color(hex: 0x7CCDD6), nearWave: Color(hex: 0x04848F), frontWave: Color(hex: 0x004C53),
                             bezel: Color(hex: 0x0A1A1E), deskSky: Color(hex: 0x7CCDD6), deskGlow: Color(hex: 0xA6E0E7), glow: (0.22, 0.34))
    static let night = Palette(window: Color(hex: 0x0E1719), side: Color(hex: 0x091012), field: Color(hex: 0x1A2629), line: Color(hex: 0x263437),
                               ink: Color(hex: 0xEAF4F6), quiet: Color(hex: 0x9FB0B5), tide: Color(hex: 0x4CBAC6), onTide: Color(hex: 0x0A1A1E),
                               picked: Color(hex: 0x123C42), raised: Color(hex: 0x33444A), off: Color(hex: 0x4A5A5F), sun: Color(hex: 0xFF7A5F),
                               skyTop: Color(hex: 0x0B3D45), skyBottom: Color(hex: 0x15707B), nearWave: Color(hex: 0x06505A), frontWave: Color(hex: 0x01252A),
                               bezel: Color(hex: 0x33444A), deskSky: Color(hex: 0x0F5660), deskGlow: Color(hex: 0x1C707B), glow: (0.07, 0.12))
}

extension EnvironmentValues {
    /// Follows day and night by itself. With Increase Contrast on, quiet text and lines get stronger.
    var palette: Palette {
        var palette = colorScheme == .dark ? Palette.night : .day
        if colorSchemeContrast == .increased {
            palette.quiet = palette.ink
            palette.line = palette.off
        }
        return palette
    }
}

extension Font {
    /// Outfit, for page titles and the name. Everything you read or click stays in the Mac's own font.
    static func outfit(_ size: CGFloat) -> Font { .custom("Outfit", fixedSize: size).weight(.semibold) }

    static func registerOutfit() {
        guard let url = Bundle.main.url(forResource: "Outfit", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}

/// A page title or a section title.
struct Title: View {
    let text: String
    var size: CGFloat = 28
    @Environment(\.palette) private var palette

    init(_ text: String, size: CGFloat = 28) {
        self.text = text
        self.size = size
    }

    var body: some View {
        Text(text).font(.outfit(size)).tracking(-0.02 * size).foregroundStyle(palette.ink).lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Note: View {
    let text: String
    @Environment(\.palette) private var palette
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 13)).lineSpacing(3).foregroundStyle(palette.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

/// Dims under a press, and lights up under the mouse.
struct WindowButtonStyle: ButtonStyle {
    var radius: CGFloat = 14
    var lights = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect(cornerRadius: radius, style: .continuous))
            .modifier(Lit(radius: radius, isOn: lights && isEnabled))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }

    private struct Lit: ViewModifier {
        let radius: CGFloat
        let isOn: Bool
        @State private var isHovering = false
        @Environment(\.palette) private var palette

        func body(content: Content) -> some View {
            content
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(palette.ink.opacity(isHovering && isOn ? 0.06 : 0))
                        .allowsHitTesting(false)
                }
                .onHover { isHovering = $0 }
                .animation(Motion.quick, value: isHovering)
        }
    }
}

/// A row of choices. The raised patch slides to the one you pick.
struct Segments<Value: Hashable>: View {
    let options: [(value: Value, name: String)]
    let selection: Value
    let id: String
    let pick: (Value) -> Void
    @Namespace private var space
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button { pick(option.value) } label: {
                    Text(option.name)
                        .font(.system(size: 14, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? palette.ink : palette.quiet)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.raised)
                                    .shadow(color: Color(hex: 0x031418).opacity(0.18), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "patch", in: space)
                            }
                        }
                }
                .buttonStyle(WindowButtonStyle(radius: 12, lights: !isOn))
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .hitTarget("w.\(id).\(option.value)")
            }
        }
        .padding(4)
        .background(palette.field, in: .rect(cornerRadius: 16, style: .continuous))
        .animation(reduceMotion ? nil : Motion.glide, value: selection)
    }
}

struct WindowSwitch: View {
    let isOn: Bool
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule().fill(isOn ? palette.tide : palette.off)
            .frame(width: 46, height: 28)
            .overlay {
                Circle().fill(isOn && scheme == .dark ? palette.onTide : .white).frame(width: 22, height: 22).offset(x: isOn ? 9 : -9)
            }
            .animation(reduceMotion ? nil : Motion.toggle, value: isOn)
    }
}

/// A setting with a switch. The whole row is the button.
struct SwitchRow: View {
    let title: String
    var note = ""
    let isOn: Bool
    let id: String
    var isLast = false
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                RowText(title: title, note: note)
                Spacer(minLength: 0)
                WindowSwitch(isOn: isOn)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(WindowButtonStyle(radius: 8, lights: false))
        .overlay(alignment: .bottom) { if !isLast { palette.line.frame(height: 1) } }
        .accessibilityLabel(title)
        .accessibilityHint(note)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .hitTarget("w.\(id)")
    }
}

struct RowText: View {
    let title: String
    let note: String
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(palette.ink)
            if !note.isEmpty { Text(note).font(.system(size: 13)).foregroundStyle(palette.quiet) }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A rounded button. Tide for allowing things, Sun for the one main button of a page, quiet for the rest.
struct WindowPill: View {
    enum Look { case tide, sun, quiet }
    let title: String
    var icon: String?
    var look = Look.quiet
    var fill = false
    let id: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let height: CGFloat = look == .sun ? 50 : 44
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
                Text(title).lineLimit(1)
            }
            .font(.system(size: look == .sun ? 16 : 15, weight: look == .quiet ? .medium : .semibold))
            .foregroundStyle(look == .tide ? palette.onTide : look == .sun ? palette.onSun : palette.ink)
            .padding(.horizontal, icon == nil ? 20 : 16)
            .frame(maxWidth: fill ? .infinity : nil)
            .frame(height: height)
            .background(look == .tide ? palette.tide : look == .sun ? palette.sun : palette.field, in: .capsule)
        }
        .buttonStyle(WindowButtonStyle(radius: height / 2))
        .hitTarget("w.\(id)")
    }
}

/// An icon button with a name for VoiceOver.
struct WindowIconButton: View {
    let icon: String
    let label: String
    let id: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.quiet).frame(width: 36, height: 36)
        }
        .buttonStyle(WindowButtonStyle(radius: 10))
        .help(label)
        .accessibilityLabel(label)
        .hitTarget("w.\(id)")
    }
}

/// Lays things out like words on a line.
struct Flow: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.frames.map(\.maxX).max() ?? 0, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            row = max(row, size.height)
        }
        return (frames, y + row)
    }
}
