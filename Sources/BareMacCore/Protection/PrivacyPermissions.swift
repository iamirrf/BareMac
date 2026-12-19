import Foundation
import SQLite3

/// Which apps you've allowed to use the camera, microphone, screen, files and more,
/// read from macOS's privacy database (needs Full Disk Access). Read only: BareMac
/// never writes to it; changes happen in System Settings or with Reset.
public struct PermissionGrant: Sendable, Hashable, Identifiable {
    public var id: String { "\(service)|\(client)" }
    public let service: String
    public let client: String
    /// `true` for an app ID, `false` for a program path.
    public let clientIsBundle: Bool
    public let allowed: Bool
    public let lastModified: Date?
}

public enum PrivacyPermissions {
    public struct Service: Sendable, Hashable {
        public let key: String
        public let title: String
        public let symbol: String
        /// System Settings pane that changes it.
        public let settingsAnchor: String
    }

    public static let services: [Service] = [
        Service(key: "kTCCServiceSystemPolicyAllFiles", title: "Full Disk Access", symbol: "externaldrive.fill", settingsAnchor: "Privacy_AllFiles"),
        Service(key: "kTCCServiceAccessibility", title: "Accessibility (control your Mac)", symbol: "accessibility", settingsAnchor: "Privacy_Accessibility"),
        Service(key: "kTCCServiceScreenCapture", title: "Screen Recording", symbol: "rectangle.dashed.badge.record", settingsAnchor: "Privacy_ScreenCapture"),
        Service(key: "kTCCServiceListenEvent", title: "Input Monitoring (sees your typing)", symbol: "keyboard", settingsAnchor: "Privacy_ListenEvent"),
        Service(key: "kTCCServiceCamera", title: "Camera", symbol: "camera", settingsAnchor: "Privacy_Camera"),
        Service(key: "kTCCServiceMicrophone", title: "Microphone", symbol: "mic", settingsAnchor: "Privacy_Microphone"),
        Service(key: "kTCCServiceAppleEvents", title: "Automation (controls other apps)", symbol: "gearshape.2", settingsAnchor: "Privacy_Automation"),
        Service(key: "kTCCServicePhotos", title: "Photos", symbol: "photo", settingsAnchor: "Privacy_Photos"),
        Service(key: "kTCCServiceAddressBook", title: "Contacts", symbol: "person.crop.circle", settingsAnchor: "Privacy_Contacts"),
        Service(key: "kTCCServiceCalendar", title: "Calendars", symbol: "calendar", settingsAnchor: "Privacy_Calendars"),
        Service(key: "kTCCServiceReminders", title: "Reminders", symbol: "checklist", settingsAnchor: "Privacy_Reminders"),
        Service(key: "kTCCServiceSystemPolicyDesktopFolder", title: "Desktop folder", symbol: "menubar.dock.rectangle", settingsAnchor: "Privacy_FilesAndFolders"),
        Service(key: "kTCCServiceSystemPolicyDocumentsFolder", title: "Documents folder", symbol: "doc", settingsAnchor: "Privacy_FilesAndFolders"),
        Service(key: "kTCCServiceSystemPolicyDownloadsFolder", title: "Downloads folder", symbol: "arrow.down.circle", settingsAnchor: "Privacy_FilesAndFolders"),
        Service(key: "kTCCServiceBluetoothAlways", title: "Bluetooth", symbol: "dot.radiowaves.left.and.right", settingsAnchor: "Privacy_Bluetooth"),
    ]

    public static func service(_ key: String) -> Service? { services.first { $0.key == key } }

    /// Your own database and the one for the whole Mac. Returns `nil` when neither can be read.
    public static func grants(home: URL) -> [PermissionGrant]? {
        let user = home.appending(path: "Library/Application Support/com.apple.TCC/TCC.db").path
        let system = "/Library/Application Support/com.apple.TCC/TCC.db"
        let a = read(databaseAt: user), b = read(databaseAt: system)
        if a == nil, b == nil { return nil }
        var seen = Set<String>()
        return ((a ?? []) + (b ?? [])).filter { seen.insert($0.id).inserted && service($0.service) != nil }
    }

    static func read(databaseAt path: String) -> [PermissionGrant]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2("file:\(path)?mode=ro", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        let query = "SELECT service, client, client_type, auth_value, last_modified FROM access"
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK, let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        var grants: [PermissionGrant] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let service = sqlite3_column_text(statement, 0), let client = sqlite3_column_text(statement, 1) else { continue }
            let modified = sqlite3_column_int64(statement, 4)
            grants.append(PermissionGrant(
                service: String(cString: service), client: String(cString: client),
                clientIsBundle: sqlite3_column_int(statement, 2) == 0,
                allowed: sqlite3_column_int(statement, 3) >= 2,
                lastModified: modified > 0 ? Date(timeIntervalSince1970: TimeInterval(modified)) : nil
            ))
        }
        return grants
    }
}
