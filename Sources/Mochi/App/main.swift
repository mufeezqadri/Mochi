import AppKit

// Before anything reads the defaults: bring settings over from the app's old
// name (Notch) or from a backup the user placed for import.
let migration = NotchMigration.live().migrateSettings()
NotchMigration.log.notice("Settings migration: import \(String(describing: migration.import), privacy: .public), old domain \(String(describing: migration.settings), privacy: .public)")

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
withExtendedLifetime(delegate) {
    app.run()
}
