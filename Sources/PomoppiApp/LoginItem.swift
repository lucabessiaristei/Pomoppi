import CoreServices
import Foundation
import ServiceManagement

// "Open Pomoppi when I log in" (SPEC.md §7), through SMAppService.mainApp:
// it registers this app's own bundle and needs no Automation permission.
//
// macOS keeps a second, older list that SMAppService neither shows nor
// removes: the classic "Open at Login" items, written by the Electron
// Pomoppi (via System Events) or by adding the app by hand in System
// Settings. An entry there kept opening Pomoppi with the setting off, so
// both ways of applying the setting clear it: off means off, and on means
// one registration, not two.
//
// Only meaningful when running from a real .app bundle: a raw `swift run`
// binary has nothing to register, so `apply` does nothing there.
enum LoginItem {
    enum Status {
        case off, on
        // Registered, but switched off in System Settings > Login Items;
        // only the user can allow it again.
        case needsApproval
    }

    static var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    static var status: Status {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return ClassicLoginItems.contains(Bundle.main.bundleURL) ? .on : .off
        }
    }

    // Applies the setting and returns what macOS ended up with, which is what
    // the checkbox has to show.
    static func apply(enabled: Bool) -> Status {
        let service = SMAppService.mainApp
        if enabled {
            if service.status != .enabled { try? service.register() }
            // Only once the new registration is in place, so a refused
            // register() never costs a working entry.
            if service.status == .enabled { ClassicLoginItems.remove(Bundle.main.bundleURL) }
        } else {
            // Whatever `status` says: it can read .notFound for a
            // registration made by an earlier build.
            try? service.unregister()
            ClassicLoginItems.remove(Bundle.main.bundleURL)
        }
        return status
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

// The LSSharedFileList API is deprecated but has no replacement for these
// entries, and unlike System Events it asks for no permission.
enum ClassicLoginItems {
    static func contains(_ app: URL) -> Bool { !items(for: app).isEmpty }

    static func remove(_ app: URL) {
        guard let list else { return }
        for item in items(for: app) { LSSharedFileListItemRemove(list, item) }
    }

    private static var list: LSSharedFileList? {
        LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue()
    }

    private static func items(for app: URL) -> [LSSharedFileListItem] {
        guard let list, let all = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem] else { return [] }
        let path = app.resolvingSymlinksInPath().path
        let flags = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
        return all.filter { item in
            guard let url = LSSharedFileListItemCopyResolvedURL(item, flags, nil)?.takeRetainedValue() else { return false }
            return (url as URL).resolvingSymlinksInPath().path == path
        }
    }
}
