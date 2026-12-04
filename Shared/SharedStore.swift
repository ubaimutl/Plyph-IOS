import Foundation
import Security

struct SharedStore {
    static let appGroup = "group.dev.ubai.plyph"

    private static let settingsKey = "plyph.settings.v1"
    private static let actionsKey = "plyph.actions.v1"
    private static let modelCacheKey = "plyph.modelCache.v1"

    private static let keychainService =
        "dev.ubai.Plyph.SharedData"

    private let sharedDefaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        sharedDefaults =
            UserDefaults(suiteName: Self.appGroup)
            ?? .standard
    }

    static var sharedContainerURL: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroup
        )
    }

    // MARK: - Settings

    func loadSettings() -> AppSettings {
        if let data = keychainData(for: Self.settingsKey),
           let value = try? decoder.decode(
               AppSettings.self,
               from: data
           ) {
            return migrateIfNeeded(value)
        }

        if let data = sharedDefaults.data(
            forKey: Self.settingsKey
        ),
        let value = try? decoder.decode(
            AppSettings.self,
            from: data
        ) {
            let migrated = migrateIfNeeded(value)
            if !Self.isAppExtension {
                save(settings: migrated)
            }

            return migrated
        }

        return AppSettings()
    }

    func save(settings: AppSettings) {
        guard let data = try? encoder.encode(settings) else {
            return
        }

        setKeychainData(
            data,
            for: Self.settingsKey
        )

        sharedDefaults.set(
            data,
            forKey: Self.settingsKey
        )
    }

    private func migrateIfNeeded(_ settings: AppSettings) -> AppSettings {
        var migrated = settings

        // Automatically migrate a legacy single Custom OpenAI-Compatible URL
        // into a named CustomProviderProfile so users keep their setup seamlessly.
        let legacyURL = migrated.configuredCustomOpenAIBaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !legacyURL.isEmpty, migrated.savedCustomProviders.isEmpty {
            let legacyModel = migrated.models[Provider.customOpenAI.id] ?? ""
            let profileID = "custom:legacy-openai"
            let profile = CustomProviderProfile(
                id: profileID,
                name: "Custom OpenAI-Compatible",
                url: legacyURL,
                model: legacyModel
            )
            migrated.savedCustomProviders = [profile]
            let legacyKey = KeychainStore.value(forAccount: Provider.customOpenAI.id)
            if !legacyKey.isEmpty, !Self.isAppExtension {
                try? KeychainStore.set(legacyKey, forAccount: profileID)
            }
            if migrated.provider == .customOpenAI && (migrated.activeProviderID ?? "").isEmpty {
                migrated.activeProviderID = profileID
            }
        }

        return migrated
    }

    // MARK: - Custom Actions

    func loadActions() -> [CustomAction] {
        if let data = keychainData(for: Self.actionsKey),
           let value = try? decoder.decode(
               [CustomAction].self,
               from: data
           ) {
            return value
        }

        if let data = sharedDefaults.data(
            forKey: Self.actionsKey
        ),
        let value = try? decoder.decode(
            [CustomAction].self,
            from: data
        ) {
            if !Self.isAppExtension {
                save(actions: value)
            }

            return value
        }

        return []
    }

    func save(actions: [CustomAction]) {
        guard let data = try? encoder.encode(actions) else {
            return
        }

        setKeychainData(
            data,
            for: Self.actionsKey
        )

        sharedDefaults.set(
            data,
            forKey: Self.actionsKey
        )
    }

    // MARK: - Cached Models (stored in App Group UserDefaults, not Keychain)

    func cachedModels(for providerID: String) -> [ModelOption] {
        guard let data = sharedDefaults.data(forKey: Self.modelCacheKey),
              let cache = try? decoder.decode([String: [ModelOption]].self, from: data)
        else { return [] }
        return cache[providerID] ?? []
    }

    func saveCachedModels(_ models: [ModelOption], for providerID: String) {
        var cache: [String: [ModelOption]] = [:]
        if let data = sharedDefaults.data(forKey: Self.modelCacheKey),
           let decoded = try? decoder.decode([String: [ModelOption]].self, from: data)
        {
            cache = decoded
        }
        cache[providerID] = models
        if let encoded = try? encoder.encode(cache) {
            sharedDefaults.set(encoded, forKey: Self.modelCacheKey)
        }
    }

    // MARK: - Shared Keychain

    private static var accessGroup: String? {
        Bundle.main.object(
            forInfoDictionaryKey: "KeychainAccessGroup"
        ) as? String
    }

    private static var isAppExtension: Bool {
        Bundle.main.bundleURL.pathExtension == "appex"
    }

    private func keychainData(
        for account: String
    ) -> Data? {
        var query: [String: Any] = [
            kSecClass as String:
                kSecClassGenericPassword,

            kSecAttrService as String:
                Self.keychainService,

            kSecAttrAccount as String:
                account,

            kSecReturnData as String:
                true,

            kSecMatchLimit as String:
                kSecMatchLimitOne
        ]

        if let accessGroup = Self.accessGroup {
            query[kSecAttrAccessGroup as String] =
                accessGroup
        }

        var result: CFTypeRef?

        let status = SecItemCopyMatching(
            query as CFDictionary,
            &result
        )

        guard status == errSecSuccess,
              let data = result as? Data else {
            return nil
        }

        return data
    }

    private func setKeychainData(
        _ data: Data,
        for account: String
    ) {
        var base: [String: Any] = [
            kSecClass as String:
                kSecClassGenericPassword,

            kSecAttrService as String:
                Self.keychainService,

            kSecAttrAccount as String:
                account
        ]

        if let accessGroup = Self.accessGroup {
            base[kSecAttrAccessGroup as String] =
                accessGroup
        }

        SecItemDelete(base as CFDictionary)

        var item = base

        item[kSecValueData as String] = data

        item[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        SecItemAdd(
            item as CFDictionary,
            nil
        )
    }
}
