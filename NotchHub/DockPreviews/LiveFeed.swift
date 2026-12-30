import AppKit
import CoreMedia
import ScreenCaptureKit

/// One video frame. It stays in graphics memory: nothing is copied or converted on the way to the screen.
nonisolated struct LiveFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
    var isNew = true    // false when it looks the same as the one before
}

/// The spot in a preview where video plays. Frames go straight to its layer, so SwiftUI redraws nothing.
final class LiveSurface: NSView {
    private(set) var frameCount = 0
    private var current: LiveFrame?     // held while on screen, so macOS doesn't reuse its memory

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.minificationFilter = .trilinear
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }      // clicks belong to the card

    func show(_ frame: LiveFrame) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = CVPixelBufferGetIOSurface(frame.buffer)?.takeUnretainedValue()
        CATransaction.commit()
        current = frame
        frameCount += 1
    }
}

/// Streams several windows at once, from when the box opens until it closes.
final class LiveFeed {
    static let maxStreams = 9
    private var streams: [WindowStream] = []
    private var isStopped = false

    init(_ windows: [WindowInfo], fit: CGSize, each: @escaping @MainActor (CGWindowID, LiveFrame) -> Void) {
        // A minimized window draws nothing, so it keeps its still picture.
        let moving = Array(windows.filter { !$0.isMinimized }.prefix(Self.maxStreams))
        guard !moving.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        let rate: Int32 = moving.count <= 3 ? 60 : 30
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
            for info in moving where !isStopped {
                guard let window = content.windows.first(where: { $0.windowID == info.id }),
                      let configuration = WindowService.configuration(for: window.frame.size, fit: fit) else { continue }
                configuration.minimumFrameInterval = CMTime(value: 1, timescale: rate)
                configuration.queueDepth = 4
                configuration.pixelFormat = kCVPixelFormatType_32BGRA
                let stream = WindowStream { [self] frame in      // stop() lets go of the streams, and so of this
                    guard !isStopped else { return }
                    each(info.id, frame)
                }
                streams.append(stream)
                stream.start(SCContentFilter(desktopIndependentWindow: window), configuration)
            }
        }
    }

    func stop() {
        isStopped = true
        streams.forEach { $0.stop() }
        streams = []
    }
}

private final class WindowStream: NSObject {
    private let output: Output
    private var stream: SCStream?
    private var isStopped = false

    init(show: @escaping @MainActor (LiveFrame) -> Void) { output = Output(show: show) }

    func start(_ filter: SCContentFilter, _ configuration: SCStreamConfiguration) {
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        self.stream = stream
        Task {
            guard !isStopped, (try? stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)) != nil else { return }
            try? await stream.startCapture()
            if isStopped { try? await stream.stopCapture() }    // the box closed while the stream was starting
        }
    }

    func stop() {
        isStopped = true
        guard let stream else { return }
        Task { try? await stream.stopCapture() }
    }

    private nonisolated final class Output: NSObject, SCStreamOutput, @unchecked Sendable {
        let queue = DispatchQueue(label: "com.macbests.notchhub.live", qos: .userInteractive)
        private let show: @MainActor (LiveFrame) -> Void
        private var last = 0        // only used on `queue`
        init(show: @escaping @MainActor (LiveFrame) -> Void) { self.show = show }

        /// macOS sends a steady stream even when nothing moves, so a few thousand pixels are compared to tell video from a still window.
        private static func fingerprint(_ buffer: CVPixelBuffer) -> Int {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
            let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
            var hasher = Hasher()
            for y in stride(from: height / 80, to: height, by: max(1, height / 40)) {
                for x in stride(from: width / 128, to: width, by: max(1, width / 64)) {
                    hasher.combine(base.load(fromByteOffset: y * row + x * 4, as: UInt32.self))
                }
            }
            return hasher.finalize()
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen,
                  let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let status = info.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
                  let buffer = sample.imageBuffer else { return }
            let look = Self.fingerprint(buffer)
            let frame = LiveFrame(buffer: buffer, isNew: look != last), show = show
            last = look
            DispatchQueue.main.async { MainActor.assumeIsolated { show(frame) } }
        }
    }
}
