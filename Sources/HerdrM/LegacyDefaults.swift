import Foundation

/// Herdrm's bundle id changed from dev.bybee.herdrm to sb.moe.herdrm in
/// 0.7.0, and with it the preferences domain. The first launch under the new
/// id copies the old domain's settings over (devices, layout, Sparkle's
/// choices), without overwriting anything the new domain already has.
/// Upstream's move of the old Keychain items is out: reading them asked for permission.
enum LegacyDefaults {
    /// Local change: Goat's own id, com.gsubils.goat. It starts from HerdrM's settings,
    /// copied once; HerdrM's stay as they are. Application Support keeps HerdrM's folder
    /// and the Keychain its item names, so devices and passwords need no copy.
    static let herdrmDomain = "sb.moe.herdrm"
    static let goatKey = "migration.herdrmDefaults"

    static func migrateToGoat(
        _ defaults: UserDefaults = .standard,
        bundleID: String? = Bundle.main.bundleIdentifier,
        from old: String = herdrmDomain
    ) {
        guard let bundleID, bundleID != old, !defaults.bool(forKey: goatKey) else { return }
        let current = defaults.persistentDomain(forName: bundleID) ?? [:]
        for (key, value) in defaults.persistentDomain(forName: old) ?? [:]
        where current[key] == nil && !key.hasPrefix("SU") {
            switch (key, (value as? NSNumber)?.doubleValue) {
            // Set while Goat was being made, not chosen by the user: Goat's defaults,
            // Herdr's sizes, take their place.
            case (TerminalDefaults.fontSizeKey, 15?), (SidebarWidth.storageKey, 268?):
                continue
            // Any other is the user's. It was in points on screen and is now a size at
            // 100 %: divided, it looks the same.
            case (TerminalDefaults.fontSizeKey, let size?), (SidebarWidth.storageKey, let size?):
                defaults.set(size / InterfaceScale.defaultFactor, forKey: key)
            default:
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: goatKey)
    }

    static let legacyDomain = "dev.bybee.herdrm"
    static let migratedKey = "migration.legacyDefaultsDomain"

    static func migrate(
        _ defaults: UserDefaults = .standard,
        bundleID: String? = Bundle.main.bundleIdentifier,
        from legacy: String = legacyDomain
    ) {
        guard let bundleID, bundleID != legacy, !defaults.bool(forKey: migratedKey) else { return }
        let current = defaults.persistentDomain(forName: bundleID) ?? [:]
        for (key, value) in defaults.persistentDomain(forName: legacy) ?? [:] where current[key] == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: migratedKey)
    }
}

enum LaunchEnvironment {
    /// Running as the host of HerdrMTests rather than as the app.
    static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
}
