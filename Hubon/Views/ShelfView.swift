import SwiftUI

struct ShelfView: View {
    let model: HubModel
    private var shelf: ShelfModel { model.shelf }
    @Environment(\.hubWidth) private var width
    @Environment(\.hubCorner) private var corner

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(shelf.items) { ShelfTile(item: $0, model: model).transition(.scale(scale: 0.9).combined(with: .opacity)) }
                    if CGFloat(shelf.items.count) * 130 + 110 <= width {
                        VStack(spacing: 4) {
                            if shelf.items.isEmpty {
                                Image(systemName: "tray.and.arrow.down").font(.system(size: 24)).foregroundStyle(Theme.accent).padding(.bottom, 4)
                                Text("Drop files here").font(.system(size: 17, weight: .semibold))
                                Text("Keep them handy, then drag them out wherever you need them.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                            } else {
                                Text("Drop files here").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                            }
                        }
                            .frame(width: width - CGFloat(shelf.items.count) * 130, height: showsFooter ? 128 : 182)
                            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
                                .strokeBorder(Color(hex: 0x5F7074), style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                    }
                }
                .animation(Motion.content, value: shelf.items)
            }
            .limitsHover()
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .clipShape(.rect(cornerRadius: corner, style: .continuous))
            Spacer(minLength: 0)
            if showsFooter {
            HStack(spacing: 8) {
                Text(status).font(.system(size: 13)).foregroundStyle(Theme.quiet).lineLimit(1)
                Spacer()
                if shelf.undoItems != nil { Pill(title: "Undo", look: .raised) { shelf.undo() } }
                if !shelf.items.isEmpty {
                    if shelf.undoItems == nil { Pill(title: "Clear", look: .raised) { shelf.clear() } }
                    Pill(title: "AirDrop all", look: .bright) { model.requestClose(); shelf.airDrop() }
                }
            }
            .frame(height: 32)
            }
        }
    }

    private var showsFooter: Bool { !shelf.items.isEmpty || shelf.undoItems != nil }

    private var status: String {
        switch shelf.items.count {
        case 0: "The shelf is empty."
        case 1: "1 file on the shelf. The original stays where it is."
        default: "\(shelf.items.count) files on the shelf. The originals stay where they are."
        }
    }
}

struct ShelfTile: View {
    let item: ShelfItem
    let model: HubModel
    @Environment(\.isExample) private var isExample

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: item.icon).resizable().frame(width: 60, height: 60)
            Text(item.name).font(.system(size: 12)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
        .padding(.top, 12)
        .padding(.horizontal, 8)
        .frame(width: 120, height: 128)
        .card()
        .lightsUp()
        .overlay { if !isExample { ShelfDragArea(item: item, model: model).help(item.name) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { NSWorkspace.shared.open(item.url) }
        .hitTarget("file.\(item.name)")
        .overlay(alignment: .topTrailing) {
            Button { model.shelf.remove(item) } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.quiet)
                    .frame(width: 30, height: 30).background(HoverPatch().padding(4)).contentShape(.rect)
            }
            .buttonStyle(HubButtonStyle())
            .accessibilityLabel("Remove \(item.name)")
            .hitTarget("remove.\(item.name)")
        }
    }
}

/// Lives for the whole drag, even though the panel closes behind it.
final class ShelfDragSource: NSObject, NSDraggingSource {
    static let shared = ShelfDragSource()
    weak var model: HubModel?

    // Copy only, so the original always stays where it is.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { model?.isDraggingOut = false }
}

/// Drag to take the file out. Double-click to open it.
struct ShelfDragArea: NSViewRepresentable {
    let item: ShelfItem
    let model: HubModel

    func makeNSView(context: Context) -> AreaView { AreaView() }
    func updateNSView(_ view: AreaView, context: Context) { view.item = item; view.model = model }

    final class AreaView: NSView {
        var item: ShelfItem?
        weak var model: HubModel?
        private var start: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            start = event.locationInWindow
            if event.clickCount == 2, let item {
                model?.requestClose()
                NSWorkspace.shared.open(item.url)
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, let item, let model,
                  hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
            self.start = nil
            model.isDraggingOut = true
            ShelfDragSource.shared.model = model
            let dragged = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let point = convert(event.locationInWindow, from: nil)
            dragged.setDraggingFrame(NSRect(x: point.x - 30, y: point.y - 30, width: 60, height: 60),
                                     contents: NSWorkspace.shared.icon(forFile: item.url.path))
            beginDraggingSession(with: [dragged], event: event, source: ShelfDragSource.shared)
        }

        override func mouseUp(with event: NSEvent) { start = nil }
    }
}
