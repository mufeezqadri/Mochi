import AppKit

// Before anything reads the defaults: put back settings macOS failed to save,
// then bring settings over from the app's old name (Notch) or from a backup
// the user placed for import.
let settingsBackup = SettingsBackup.live()
let restored = settingsBackup.restore()
if !restored.isEmpty {
    SettingsBackup.log.notice("Restored \(restored.count, privacy: .public) settings from the backup")
}
let migration = NotchMigration.live().migrateSettings()
NotchMigration.log.notice("Settings migration: import \(String(describing: migration.import), privacy: .public), old domain \(String(describing: migration.settings), privacy: .public)")

settingsBackup.start()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
withExtendedLifetime(delegate) {
    app.run()
}
