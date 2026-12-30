import SwiftUI

/// A small seascape for when nothing is playing. Plain shapes, because a Canvas would keep about 50 MB
/// of graphics memory busy for one still picture.
struct Seascape: View {
    var body: some View {
        ZStack {
            Self.color(0xF2C9A1)
            Sun().fill(Self.color(0xE8543F))
            Wave(top: 78).fill(Self.color(0x2C7F8C))
            Wave(top: 102).fill(Self.color(0x0F3C49))
        }
    }

    private static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    private static func fit(_ path: Path, _ rect: CGRect) -> Path {
        path.applying(CGAffineTransform(scaleX: rect.width / 132, y: rect.height / 132)).offsetBy(dx: rect.minX, dy: rect.minY)
    }

    private struct Sun: Shape {
        func path(in rect: CGRect) -> Path { fit(Path(ellipseIn: CGRect(x: 66, y: 24, width: 44, height: 44)), rect) }
    }

    private struct Wave: Shape {
        let top: CGFloat
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: top))
            path.addCurve(to: CGPoint(x: 84, y: top), control1: CGPoint(x: 30, y: top - 18), control2: CGPoint(x: 52, y: top + 14))
            path.addQuadCurve(to: CGPoint(x: 132, y: top - 4), control: CGPoint(x: 110, y: top - 12))
            path.addLine(to: CGPoint(x: 132, y: 132))
            path.addLine(to: CGPoint(x: 0, y: 132))
            return fit(path, rect)
        }
    }
}

/// The cover or video picture. Videos keep their wide shape. Without a picture, shows the app's icon.
struct PlayerArt: View {
    let player: PlayerModel
    static let width: CGFloat = 148

    var body: some View {
        Group {
            if let art = player.art {
                let ratio = art.size.height > 0 ? art.size.width / art.size.height : 1
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    .contentTransition(.opacity)
                    .frame(width: Self.width, height: min(Self.width, max(76, Self.width / max(ratio, 0.1))))
            } else if player.media != nil {
                Theme.card.overlay {
                    if let icon = player.appIcon {
                        Image(nsImage: icon).resizable().frame(width: 84, height: 84)
                    } else {
                        Image(systemName: "play.rectangle").font(.system(size: 44)).foregroundStyle(Theme.quiet)
                    }
                }
                .frame(width: Self.width, height: Self.width)
            } else {
                Seascape().frame(width: Self.width, height: Self.width)
            }
        }
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
        .animation(Motion.content, value: player.media?.title)
    }
}

/// The tiny picture beside the closed notch.
struct PlayerThumbnail: View {
    let player: PlayerModel

    var body: some View {
        if let art = player.art {
            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).frame(width: 22, height: 22).clipShape(.rect(cornerRadius: 6))
        } else if let icon = player.appIcon {
            Image(nsImage: icon).resizable().frame(width: 24, height: 24)
        } else {
            Image(systemName: "play.fill")
        }
    }
}

struct PlayerView: View {
    let player: PlayerModel
    let close: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            if let media = player.media {
                Button { close(); player.openApp() } label: {
                    PlayerArt(player: player).overlay { ArtHighlight() }.contentShape(.rect(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(HubButtonStyle())
                .help("Go to \(player.appName)")
                .accessibilityLabel("Go to \(player.appName)")
                .hitTarget("player.art")

                VStack(alignment: .leading, spacing: 0) {
                    Text(media.title).font(.system(size: 18, weight: .semibold)).lineLimit(1).help(media.title)
                    Text(player.subtitle).foregroundStyle(Theme.quiet).lineLimit(1).padding(.top, 1)
                    SeekBar(player: player, duration: media.duration).padding(.top, 8)
                    controls.padding(.top, 2)
                }
            } else {
                PlayerArt(player: player).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.isUnavailable ? "Player unavailable" : "Nothing playing").font(.system(size: 18, weight: .semibold))
                    Text(player.isUnavailable ? "This version of macOS doesn’t share what’s playing." : "Play a song or video in any app and it shows up here.")
                        .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Only the buttons that the playing app supports.
    private var controls: some View {
        HStack(spacing: 0) {
            if player.can(.previous) { control("backward.fill", 17, "Previous", "previous") { player.skip(.previous) } }
            if player.showsJumps { control("gobackward.10", 18, "Back 10 seconds", "back") { player.jump(-10) } }
            control(player.isPlaying ? "pause.fill" : "play.fill", 25, player.isPlaying ? "Pause" : "Play", "toggle") { player.toggle() }
                .disabled(!player.can(.toggle))
            if player.showsJumps { control("goforward.10", 18, "Forward 10 seconds", "forward") { player.jump(10) } }
            if player.can(.next) { control("forward.fill", 17, "Next", "next") { player.skip(.next) } }
        }
        .frame(maxWidth: .infinity)
    }

    private func control(_ icon: String, _ size: CGFloat, _ label: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size))
                .contentTransition(.symbolEffect(.replace))
                .animation(Motion.content, value: icon)
                .frame(maxWidth: 48).frame(height: 40)
                .background(HoverPatch().padding(.vertical, 2))
                .contentShape(.rect)
        }
        .buttonStyle(HubButtonStyle())
        .help(label)
        .accessibilityLabel(label)
        .hitTarget("player.\(name)")
    }
}

private struct ArtHighlight: View {
    @Environment(\.isHubHovering) private var isHovering
    var body: some View { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(isHovering ? 0.16 : 0)) }
}

/// Shows the position. Click or drag to go to another part.
struct SeekBar: View {
    let player: PlayerModel
    let duration: Double
    @State private var dragged: Double?     // 0 to 1, only while dragging

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let position = dragged.map { $0 * duration } ?? player.currentPosition(now: context.date)
            VStack(spacing: 0) {
                GeometryReader { space in
                    SeekTrack(fraction: duration > 0 ? position / duration : 1, isDragging: dragged != nil)
                        .contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { dragged = Self.fraction($0.location.x, space.size.width) }
                            .onEnded { drag in
                                player.seek(to: Self.fraction(drag.location.x, space.size.width) * duration)
                                dragged = nil
                            }, isEnabled: player.can(.seek))
                }
                .frame(height: 16)
                .lightsUp()
                .hitTarget("player.bar")
                HStack {
                    Text(duration > 0 ? TimerModel.label(Int(position)) : "Live")
                    Spacer()
                    if duration > 0 { Text(TimerModel.label(Int(duration))) }
                }
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Theme.quiet)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue(duration > 0 ? "\(TimerModel.label(Int(position))) of \(TimerModel.label(Int(duration)))" : "Live")
            .accessibilityAdjustableAction { player.jump($0 == .increment ? 10 : -10) }
        }
    }

    static func fraction(_ x: CGFloat, _ width: CGFloat) -> Double { width > 0 ? min(max(0, x / width), 1) : 0 }
}

/// Grows a little under the mouse, so you can tell it is clickable.
private struct SeekTrack: View {
    let fraction: Double
    let isDragging: Bool
    @Environment(\.isHubHovering) private var isHovering

    var body: some View {
        GeometryReader { space in
            Capsule().fill(Theme.control)
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: space.size.width * min(max(0, fraction), 1)) }
                .clipShape(.capsule)
                .frame(height: isHovering || isDragging ? 8 : 4)
                .frame(maxHeight: .infinity)
                .animation(Motion.quick, value: isHovering || isDragging)
                .animation(isDragging ? nil : Motion.content, value: fraction)
        }
    }
}
