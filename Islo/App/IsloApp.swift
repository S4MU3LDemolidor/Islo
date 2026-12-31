import SwiftUI

@main
struct IsloApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Islo", systemImage: "capsule.fill") {
            Button(L("Add To-Do")) { AppCore.shared.quickAdd() }
            Button(L("Check Camera")) { AppCore.shared.checkCamera() }
            Button(AppCore.shared.audio.isMicMuted ? L("Unmute Microphone") : L("Mute Microphone")) { AppCore.shared.audio.toggleMicMute() }
            Divider()
            Button(L("Pick a Color")) { AppCore.shared.pickColor() }
            Button(AppCore.shared.awake.isOn ? L("Let This Mac Sleep") : L("Keep This Mac Awake")) {
                let awake = AppCore.shared.awake
                if awake.isOn { awake.turnOff() } else { awake.turnOn(for: nil) }
            }
            Divider()
            Button(L("Take the Tour")) { AppCore.shared.startTour(after: 0.3) }
            Button(L("Settings…")) { AppCore.shared.showSettings() }
                .keyboardShortcut(",")
            Divider()
            Button(L("Quit Islo")) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests load inside the app; keep the island out of their way.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        AppCore.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) { AppCore.shared.stop() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        AppCore.shared.showSettings()
        return false
    }
}
