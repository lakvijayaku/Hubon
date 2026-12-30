import XCTest
import QuartzCore
@testable import NotchHub

/// Counts the frames the screen really gets while the panel moves.
final class SmoothnessTests: XCTestCase {
    private final class Meter: NSObject {
        var times: [Double] = []
        @objc func frame(_ link: CADisplayLink) { times.append(CACurrentMediaTime()) }
    }

    func testAnimationsStaySmooth() async {
        let rig = Rig(); defer { rig.tearDown() }
        rig.play("Movie", artist: "Channel", app: "com.google.Chrome", duration: 1200, position: 300, wideArt: true)
        if ProcessInfo.processInfo.environment["COLD"] == nil { await WarmUp.run(rig.model) }
        rig.settle(0.5)
        func measure(_ name: String, _ change: (Int) -> Void) {
            var late = 0, total = 0, worst = 0.0, rounds: [Int] = []
            for round in 0..<14 {
                let meter = Meter(), link = rig.controller.panel.contentView!.displayLink(target: meter, selector: #selector(Meter.frame))
                link.add(to: .main, forMode: .common)
                rig.settle(0.1); let start = CACurrentMediaTime()
                change(round); rig.settle(0.55); link.invalidate()
                let moving = [start] + meter.times.filter { $0 > start }
                let gaps = zip(moving.dropFirst(), moving).map { $0 - $1 }
                total += gaps.count; late += gaps.filter { $0 > 0.025 }.count; worst = max(worst, gaps.max() ?? 1)
                rounds.append(Int((gaps.max() ?? 1) * 1000))
            }
            print("SMOOTH \(name): \(total) frames, \(late) late, longest \(Int(worst * 1000)) ms, each time \(rounds)")
            XCTAssertGreaterThan(total, 350, name)
            XCTAssertLessThan(Double(late) / Double(total), 0.08, "\(name) drops frames")
        }
        measure("open and close") { $0 % 2 == 0 ? rig.controller.open() : rig.controller.close() }
        rig.controller.open(); rig.settle(0.5)
        measure("switch tabs") { rig.model.show(HubTab.allCases[($0 + 1) % HubTab.allCases.count]) }
    }
}
