import AppKit
import CoreAudio
import CoreWLAN
import IOKit.ps
import IOKit.pwr_mgt

/// Opens the exact page in System Settings where a permission lives.
enum SystemSettings: String {
    case pasteboard = "Privacy_Pasteboard", calendars = "Privacy_Calendars"
    case automation = "Privacy_Automation", accessibility = "Privacy_Accessibility", screenRecording = "Privacy_ScreenCapture"

    static func open(_ page: SystemSettings) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?" + page.rawValue) {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Everything that changes the Mac goes through here, so tests can swap in a pretend one.
protocol SystemControl: AnyObject {
    var isAwake: Bool { get }
    var isDark: Bool { get }
    var iconsHidden: Bool { get }
    var micMuted: Bool? { get }     // nil when there is no microphone
    var wifiOn: Bool? { get }       // nil when there is no Wi-Fi
    func setWifi(_ on: Bool) -> Bool
    func emptyTrash() async -> TrashResult
    func lockScreen()
    func setAwake(_ on: Bool) -> Bool
    func setDark(_ on: Bool) async -> Bool
    func setIconsHidden(_ on: Bool)
    func setMicMuted(_ on: Bool) -> Bool
    func openScreenshot()
    func openDownloads()
    func pickColor(_ done: @escaping (String?) -> Void)
    func saveNote(_ text: String) async -> Bool
    func open(_ windows: [SceneWindow], in area: NSRect) async -> ScenesModel.Outcome
    func playDoneSound()
}

/// Runs AppleScript in a separate process, so a slow reply never freezes the panel.
enum AppleScript {
    struct Result { var output: String; var error: String; var ok: Bool }

    nonisolated static func run(_ script: String, arguments: [String] = []) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                let output = Pipe(), error = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", script] + arguments
                process.standardOutput = output
                process.standardError = error
                do { try process.run() } catch {
                    return continuation.resume(returning: Result(output: "", error: error.localizedDescription, ok: false))
                }
                let out = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let err = String(decoding: error.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
                continuation.resume(returning: Result(output: out.trimmingCharacters(in: .newlines), error: err,
                                                      ok: process.terminationStatus == 0))
            }
        }
    }
}

final class MacSystem: SystemControl {
    private var assertion: IOPMAssertionID?
    private var sampler: NSColorSampler?
    private let windowManager = "com.apple.WindowManager" as CFString
    private let hideKey = "StandardHideDesktopIcons" as CFString

    var isAwake: Bool { assertion != nil }

    func setAwake(_ on: Bool) -> Bool {
        if on, assertion == nil {
            var id: IOPMAssertionID = 0
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                              IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                              "Hubon: Keep awake" as CFString, &id) == kIOReturnSuccess else { return false }
            assertion = id
        } else if !on, let id = assertion {
            IOPMAssertionRelease(id)
            assertion = nil
        }
        return true
    }

    var isDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    func setDark(_ on: Bool) async -> Bool {
        await AppleScript.run("tell application id \"com.apple.systemevents\" to tell appearance preferences to set dark mode to \(on)").ok
    }

    /// The same switch as System Settings > Desktop & Dock > Show Items. Finder keeps running.
    var iconsHidden: Bool {
        CFPreferencesAppSynchronize(windowManager)
        return CFPreferencesGetAppBooleanValue(hideKey, windowManager, nil)
    }

    func setIconsHidden(_ on: Bool) {
        CFPreferencesSetAppValue(hideKey, on ? kCFBooleanTrue : nil, windowManager)
        CFPreferencesAppSynchronize(windowManager)
    }

    private var microphone: AudioDeviceID? {
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private var muteAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                         mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)

    var micMuted: Bool? {
        guard let microphone, AudioObjectHasProperty(microphone, &muteAddress) else { return nil }
        var value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(microphone, &muteAddress, 0, nil, &size, &value) == noErr ? value != 0 : nil
    }

    func setMicMuted(_ on: Bool) -> Bool {
        guard let microphone, AudioObjectHasProperty(microphone, &muteAddress) else { return false }
        var value: UInt32 = on ? 1 : 0
        return AudioObjectSetPropertyData(microphone, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    func openScreenshot() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"), configuration: .init())
    }

    func openDownloads() {
        if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first { NSWorkspace.shared.open(url) }
    }

    func pickColor(_ done: @escaping (String?) -> Void) {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            MainActor.assumeIsolated {
                self?.sampler = nil
                done(color.flatMap(Self.hex))
            }
        }
    }

    static func hex(_ color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let parts = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }

    static func noteHTML(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    }

    func saveNote(_ text: String) async -> Bool {
        // The text goes in as an argument, never as part of the script, so quotes can't break it.
        await AppleScript.run("""
        on run argv
            tell application id "com.apple.Notes" to make new note with properties {body:item 1 of argv}
        end run
        """, arguments: [Self.noteHTML(text)]).ok
    }

    func open(_ windows: [SceneWindow], in area: NSRect) async -> ScenesModel.Outcome {
        await SceneRunner.run(windows, in: area)
    }

    var wifiOn: Bool? { CWWiFiClient.shared().interface()?.powerOn() }

    func setWifi(_ on: Bool) -> Bool {
        guard let wifi = CWWiFiClient.shared().interface() else { return false }
        do { try wifi.setPower(on); return true } catch { return false }
    }

    func emptyTrash() async -> TrashResult {
        // Finder does the deleting, exactly as if you chose Empty Trash there.
        let result = await AppleScript.run("""
        tell application id "com.apple.finder"
            if (count of items of trash) is 0 then return "empty"
            empty trash
            return "done"
        end tell
        """)
        if result.ok { return result.output == "empty" ? .alreadyEmpty : .emptied }
        return result.error.contains("-1743") ? .notAllowed : .failed
    }

    /// Apple has no public way for an app to lock the screen at once, so this uses the one the Apple menu uses.
    func lockScreen() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
              let symbol = dlsym(library, "SACLockScreenImmediate") else { return }
        _ = unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)()
    }

    func playDoneSound() { NSSound(named: "Glass")?.play() }
}

/// Tells us when the charger is plugged in.
final class PowerWatcher {
    var onPluggedIn: (Int) -> Void = { _ in }
    private var source: CFRunLoopSource?
    private var wasCharging: Bool?

    func start() {
        wasCharging = Self.read()?.plugged
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated { Unmanaged<PowerWatcher>.fromOpaque(context).takeUnretainedValue().changed() }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
    }

    private func changed() { if let state = Self.read() { update(plugged: state.plugged, percent: state.percent) } }

    func update(plugged: Bool, percent: Int) {
        if plugged, wasCharging == false { onPluggedIn(percent) }
        wasCharging = plugged
    }

    private static func read() -> (plugged: Bool, percent: Int)? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        for source in IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef] {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = details[kIOPSCurrentCapacityKey] as? Int, let most = details[kIOPSMaxCapacityKey] as? Int, most > 0
            else { continue }
            return (details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, now * 100 / most)
        }
        return nil
    }
}
