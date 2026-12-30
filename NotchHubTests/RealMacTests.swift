import XCTest
@testable import NotchHub

/// Flips the real Mac switches for a moment and puts each one back.
final class RealMacTests: XCTestCase {
    func testKeepAwake() throws {
        func active() throws -> Bool {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); process.arguments = ["-g", "assertions"]; process.standardOutput = pipe
            try process.run()
            return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains("Notch Hub: Keep awake")
        }
        let mac = MacSystem()
        XCTAssertTrue(mac.setAwake(true)); XCTAssertTrue(try active())
        XCTAssertTrue(mac.setAwake(false)); XCTAssertFalse(try active())
    }

    func testMicrophone() throws {
        let mac = MacSystem()
        guard let before = mac.micMuted else { throw XCTSkip("No microphone") }
        defer { _ = mac.setMicMuted(before) }
        XCTAssertTrue(mac.setMicMuted(!before)); XCTAssertEqual(mac.micMuted, !before)
        XCTAssertTrue(mac.setMicMuted(before)); XCTAssertEqual(mac.micMuted, before)
    }

    func testDesktopIcons() {
        let mac = MacSystem(), before = mac.iconsHidden
        defer { mac.setIconsHidden(before) }
        mac.setIconsHidden(!before); XCTAssertEqual(MacSystem().iconsHidden, !before)
        mac.setIconsHidden(before); XCTAssertEqual(MacSystem().iconsHidden, before)
    }

    func testShortcutRegisters() {
        let key = HotKey(key: 45, modifiers: 0x0800) {}
        XCTAssertTrue(key.isRegistered)
        key.remove()
    }
}
