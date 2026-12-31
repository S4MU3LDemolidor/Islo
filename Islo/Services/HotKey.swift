import AppKit
import Carbon.HIToolbox
import Observation

/// A keyboard shortcut that works in every app. macOS delivers just this one, so it needs no permission.
final class HotKey {
    nonisolated struct Combo: Codable, Equatable, Sendable {
        var keyCode: Int
        /// The keys held down with it, as `NSEvent.ModifierFlags`.
        var modifiers: UInt
        /// What's printed on the key.
        var key: String

        static let optionSpace = Combo(keyCode: kVK_Space, modifiers: NSEvent.ModifierFlags.option.rawValue, key: " ")

        init(keyCode: Int, modifiers: UInt, key: String) { (self.keyCode, self.modifiers, self.key) = (keyCode, modifiers, key) }

        /// Nil unless Command, Option or Control is held, because anything else would get in the way of typing.
        init?(keyCode: Int, flags: NSEvent.ModifierFlags, characters: String?) {
            let flags = flags.intersection([.command, .option, .control, .shift])
            guard !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
            self.init(keyCode: keyCode, modifiers: flags.rawValue, key: characters?.uppercased() ?? "")
        }

        var flags: NSEvent.ModifierFlags { .init(rawValue: modifiers) }

        var carbonModifiers: UInt32 {
            let pairs: [(NSEvent.ModifierFlags, Int)] = [(.command, cmdKey), (.option, optionKey), (.control, controlKey), (.shift, shiftKey)]
            return UInt32(pairs.reduce(0) { flags.contains($1.0) ? $0 | $1.1 : $0 })
        }

        /// ⌥ Space, ⌃⌘ T
        var title: String {
            let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            let names = [kVK_Space: L("Space"), kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
                         kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
            return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + " " + (names[keyCode] ?? key)
        }
    }

    var onPress: (() -> Void)?
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Returns false when macOS won't hand over this shortcut.
    @discardableResult
    func register(_ combo: Combo) -> Bool {
        unregister()
        if handler == nil {
            var press = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                guard let context else { return noErr }
                let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
                // Waits until macOS is done with the key press. Before that, SwiftUI ignores a request for the cursor.
                DispatchQueue.main.async { hotKey.onPress?() }
                return noErr
            }, 1, &press, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x49534C4F), id: 1) // "ISLO"
        return RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }
}

@Observable
final class ShortcutStatus {
    /// Settings is listening for a new shortcut, so the current one is off for the moment.
    var isRecording = false
    var isRefused = false
}
