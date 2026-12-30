import SwiftUI

@Observable
final class PreviewModel {
    var appName = ""
    var appIcon = NSImage()
    var windows: [WindowInfo] = []
    var images: [CGWindowID: CGImage] = [:]
    var surfaces: [CGWindowID: LiveSurface] = [:]   // windows that are streaming
    var playing: Set<CGWindowID> = []               // of those, the ones where something moves
    var layout = BoxLayout()
    var hovered: BoxPart?
    var canOpenNew = false
    var canCapture = true
    var edge = DockEdge.bottom
    var tail: CGFloat = 0
    @ObservationIgnored var act: (BoxPart) -> Void = { _ in }
}

/// The black box and its pointer.
struct BoxShape: Shape {
    var edge: DockEdge
    var tail: CGFloat

    func path(in rect: CGRect) -> Path {
        let t = DockGeometry.tail
        let box = switch edge {
        case .bottom: CGRect(x: 0, y: 0, width: rect.width, height: rect.height - t)
        case .left: CGRect(x: t, y: 0, width: rect.width - t, height: rect.height)
        case .right: CGRect(x: 0, y: 0, width: rect.width - t, height: rect.height)
        }
        let tip = switch edge {
        case .bottom: CGPoint(x: tail, y: box.maxY - 4)
        case .left: CGPoint(x: box.minX + 4, y: tail)
        case .right: CGPoint(x: box.maxX - 4, y: tail)
        }
        let square = Path(roundedRect: CGRect(x: -8.5, y: -8.5, width: 17, height: 17), cornerRadius: 4)
            .applying(CGAffineTransform(rotationAngle: .pi / 4))
            .applying(CGAffineTransform(translationX: tip.x, y: tip.y))
        return Path(roundedRect: box, cornerRadius: 24, style: .continuous).union(square)
    }
}

struct PreviewView: View {
    let model: PreviewModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            header
            if model.layout.isLocked { banner }
            if model.windows.isEmpty { empty }
            ForEach(Array(model.windows.prefix(model.layout.cards.count).enumerated()), id: \.element.id) { index, window in
                WindowCard(model: model, window: window, index: index)
                    .placed(model.layout.frame(of: .card(index)))
            }
        }
        .frame(width: model.layout.size.width, height: model.layout.size.height, alignment: .topLeading)
        .padding(model.edge == .bottom ? .bottom : model.edge == .left ? .leading : .trailing, DockGeometry.tail)
        .background(BoxShape(edge: model.edge, tail: model.tail).fill(.black))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .transaction { $0.animation = nil }     // highlights appear in the very next frame
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(nsImage: model.appIcon).resizable().frame(width: 22, height: 22)
            Text(model.appName).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            if model.layout.hiddenCount > 0 {
                Text("+\(model.layout.hiddenCount) more").font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize()
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 8)
        .padding(.trailing, 40)
        .frame(width: max(0, model.layout.size.width - BoxLayout.padding * 2), height: 32)
        .offset(x: BoxLayout.padding, y: BoxLayout.padding)
        .overlay(alignment: .topLeading) {
            if model.canOpenNew, !model.windows.isEmpty {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.title)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(model.hovered == .newWindow ? Theme.raised : .clear, in: .circle)
                    .pressable("New window") { model.act(.newWindow) }
                    .placed(model.layout.frame(of: .newWindow))
            }
        }
    }

    private var banner: some View {
        HStack {
            Text("Screen Recording is off")
            Spacer(minLength: 4)
            Text("Turn on").fontWeight(.semibold).foregroundStyle(Theme.accent)
        }
        .font(.system(size: 13)).lineLimit(1)
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
        .background(model.hovered == .turnOn ? Theme.raised : Theme.card, in: .rect(cornerRadius: 14, style: .continuous))
        .pressable("Turn on Screen Recording") { model.act(.turnOn) }
        .placed(model.layout.frame(of: .turnOn))
    }

    private var empty: some View {
        VStack(spacing: 3) {
            Text("No open windows").font(.system(size: 14, weight: .semibold))
            Text("Click to open one").font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(model.hovered == .openOne ? Theme.raised : Theme.card, in: .rect(cornerRadius: 16, style: .continuous))
        .pressable("Open a window") { model.act(.openOne) }
        .placed(model.layout.frame(of: .openOne))
    }
}

private extension View {
    func placed(_ rect: CGRect) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height)).offset(x: rect.minX, y: rect.minY)
    }
    /// For VoiceOver. Mouse clicks are handled by the box itself.
    func pressable(_ label: String, action: @escaping () -> Void) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityAddTraits(.isButton).accessibilityAction { action() }
    }
}

private struct LiveView: NSViewRepresentable {
    let surface: LiveSurface
    func makeNSView(context: Context) -> LiveSurface { surface }
    func updateNSView(_ view: LiveSurface, context: Context) {}
}

/// Three small moving bars, drawn by the graphics chip so they cost nothing. Still when Reduce Motion is on.
private struct PlayingBars: NSViewRepresentable {
    final class Bars: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        init() {
            super.init(frame: CGRect(x: 0, y: 0, width: 12, height: 11))
            wantsLayer = true
            for (index, height) in [7.0, 11, 8].enumerated() {
                let bar = CALayer()
                bar.backgroundColor = NSColor(Theme.accent).cgColor
                bar.cornerRadius = 1.25
                bar.anchorPoint = CGPoint(x: 0.5, y: 0)
                bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: height)
                bar.position = CGPoint(x: 1.25 + CGFloat(index) * 4.5, y: 0)
                layer?.addSublayer(bar)
                guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { continue }
                let move = CABasicAnimation(keyPath: "transform.scale.y")
                move.fromValue = 0.45
                move.toValue = 1
                move.duration = 0.45
                move.autoreverses = true
                move.repeatCount = .infinity
                move.isRemovedOnCompletion = false
                move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                move.timeOffset = Double(index) * 0.3
                bar.add(move, forKey: "move")
            }
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override var intrinsicContentSize: NSSize { NSSize(width: 12, height: 11) }
    }
    func makeNSView(context: Context) -> Bars { Bars() }
    func updateNSView(_ view: Bars, context: Context) {}
}

private struct WindowCard: View {
    let model: PreviewModel
    let window: WindowInfo
    let index: Int

    private var isHovered: Bool { model.hovered?.window == index }
    private var title: String { window.title.isEmpty ? model.appName : window.title }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.card)
                picture
            }
            .clipShape(.rect(cornerRadius: 9, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(isHovered ? 0.3 : 0.12)) }
            .overlay(alignment: .bottomLeading) {
                if let tag = window.tag {
                    Text(tag).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        .padding(.horizontal, 9).frame(height: 22)
                        .background(.black.opacity(0.8), in: .capsule)
                        .padding(7)
                }
            }
            .frame(height: model.layout.thumbHeight)
            HStack(spacing: 7) {
                if model.playing.contains(window.id) { PlayingBars().frame(width: 12, height: 11) }
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
            }
            .foregroundStyle(isHovered ? .white : Theme.title)
            .frame(height: 18)
        }
        .padding(BoxLayout.cardInset)
        .background(isHovered ? Theme.raised : .clear, in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, window.tag].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.act(.card(index)) }
        .accessibilityAction(named: "Put on the left half") { model.act(.left(index)) }
        .accessibilityAction(named: "Put on the right half") { model.act(.right(index)) }
        .accessibilityAction(named: "Close window") { if window.canClose { model.act(.close(index)) } }
        .overlay(alignment: .topLeading) {
            if isHovered {
                action(.left(index), "rectangle.lefthalf.filled")
                action(.right(index), "rectangle.righthalf.filled")
                if window.canClose { action(.close(index), "xmark") }
            }
        }
    }

    private func action(_ part: BoxPart, _ symbol: String) -> some View {
        let frame = model.layout.frame(of: part), card = model.layout.frame(of: .card(index))
        return Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(model.hovered == part ? .black : .white)
            .background(model.hovered == part ? Color.white : .black.opacity(0.78), in: .rect(cornerRadius: 9, style: .continuous))
            .placed(frame.offsetBy(dx: -card.minX, dy: -card.minY))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var picture: some View {
        if let surface = model.surfaces[window.id] {
            LiveView(surface: surface).aspectRatio(window.size, contentMode: .fit)
        } else if let image = model.images[window.id] {
            Image(decorative: image, scale: 2).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .opacity(window.isMinimized ? 0.75 : 1)
        } else {
            Image(nsImage: model.appIcon).resizable().frame(width: 44, height: 44)
        }
    }
}
