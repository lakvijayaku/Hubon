import XCTest
@testable import Hubon

/// Flips the real Mac switches for a moment and puts each one back.
final class RealMacTests: XCTestCase {
    func testKeepAwake() throws {
        func active() throws -> Bool {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); process.arguments = ["-g", "assertions"]; process.standardOutput = pipe
            try process.run()
            return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains("Hubon: Keep awake")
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

    /// Only reads. Turning Wi-Fi off in a test would cut off whatever you are doing.
    func testSeesWifi() throws {
        guard let isOn = MacSystem().wifiOn else { throw XCTSkip("No Wi-Fi") }
        if isOn { XCTAssertTrue(MacSystem().setWifi(true), "asking for what it already is changes nothing") }
    }

    /// Checks that macOS still has the function, without locking you out.
    func testLockScreenExists() {
        XCTAssertNotNil(dlsym(dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW), "SACLockScreenImmediate"))
    }

    func testShortcutRegisters() {
        let key = HotKey(Shortcut(key: 45, modifiers: [.control, .option, .shift, .command])) {}
        XCTAssertTrue(key.isRegistered)
        key.remove()
    }
}
