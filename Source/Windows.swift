// How Notchsill's windows behave with Spaces and full-screen apps, kept in one place so it can be checked.
//
// The rule: no window ever opens by itself over a full-screen app. Settings and the welcome are ordinary windows on a desktop
// Space. The notch panel is there: it shows a running timer, the next event and music, and otherwise nothing until you point at
// it (Layout.activity). Settings > Behavior can show less, everything, or take the panel down ("Never").

import AppKit

@MainActor
enum WindowRules {
    static let settingsBehavior: NSWindow.CollectionBehavior = [.managed, .participatesInCycle, .fullScreenNone]
    static let panelBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    static let panelOverFullScreenBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    /// Just above the menu bar and its icons.
    static let panelLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)

    static func configureSettings(_ window: NSWindow) {
        window.level = .normal
        window.collectionBehavior = settingsBehavior
    }

    static func configurePanel(_ panel: NSPanel, overFullScreen: Bool) {
        panel.level = panelLevel
        panel.collectionBehavior = overFullScreen ? panelOverFullScreenBehavior : panelBehavior
    }
}

/// Which displays a full-screen app has right now, asked of the window server's list of Spaces (read only).
@MainActor
enum Spaces {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Copy = @convention(c) (Int32, CFString?) -> Unmanaged<CFArray>?
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static let connection: Connection? = handle.flatMap { dlsym($0, "CGSMainConnectionID") }.map { unsafeBitCast($0, to: Connection.self) }
    private static let copy: Copy? = handle.flatMap { dlsym($0, "CGSCopyManagedDisplaySpaces") }.map { unsafeBitCast($0, to: Copy.self) }

    /// Full-screen (and split view) Spaces have type 4; ordinary desktops 0.
    static func fullScreen() -> Set<CGDirectDisplayID> { Set(fullScreenApps().keys) }

    /// The same displays, each with the apps in that Space.
    static func fullScreenApps() -> [CGDirectDisplayID: Set<String>] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return [:] }
        let active = Array(ids.prefix(Int(n)))
        guard let connection, let copy, let list = copy(connection(), nil)?.takeRetainedValue() as? [[String: Any]] else {
            return Dictionary(uniqueKeysWithValues: active.filter { covered(CGDisplayBounds($0)) }.map { ($0, []) })
        }
        var out: [CGDirectDisplayID: Set<String>] = [:]
        for d in list {
            guard let space = d["Current Space"] as? [String: Any], space["type"] as? Int == 4 else { continue }
            // One process, or a list of them in split view.
            let pids = (space["pid"] as? [Int]) ?? (space["pid"] as? Int).map { [$0] } ?? []
            let apps = Set(pids.compactMap { NSRunningApplication(processIdentifier: pid_t($0))?.bundleIdentifier })
            let name = d["Display Identifier"] as? String ?? ""
            // With "Displays have separate Spaces" off there is one entry for all of them.
            if name == "Main" { return Dictionary(uniqueKeysWithValues: Set(active).map { ($0, apps) }) }
            for id in active where uuid(id) == name { out[id] = apps }
        }
        return out
    }

    private static func uuid(_ id: CGDirectDisplayID) -> String? {
        guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, u) as String
    }

    /// Only if the window server's list is missing: a full-screen display has no menu bar window.
    private static func covered(_ bounds: CGRect) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        return !list.contains { w in
            guard (w[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.mainMenuWindow)), let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
            return abs(r.minX - bounds.minX) < 1 && abs(r.minY - bounds.minY) < 1 && abs(r.width - bounds.width) < 1
        }
    }
}
