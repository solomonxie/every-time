import Foundation

/// A copy of a labor taken just before joining, on this device only, so the join can be undone.
enum JoinBackup {
    static func key(_ profileID: UUID) -> String { "join.preJoin.\(profileID.uuidString)" }

    /// Keeps the first copy: joining again later doesn't replace it.
    static func savePreJoin(_ profile: LaborProfile, in defaults: UserDefaults = AppData.defaults) {
        guard defaults.object(forKey: key(profile.id)) == nil else { return }
        defaults.encode(profile, key(profile.id))
    }

    static func preJoin(_ profileID: UUID, in defaults: UserDefaults = AppData.defaults) -> LaborProfile? {
        defaults.decoded(key(profileID))
    }

    /// Puts the saved copy back in the labor list; false when there is none.
    @discardableResult
    static func restorePreJoin(_ profileID: UUID, in defaults: UserDefaults = AppData.defaults) -> Bool {
        guard let saved = preJoin(profileID, in: defaults) else { return false }
        var profiles: [LaborProfile] = defaults.decoded(LaborStore.profilesKey) ?? []
        if let i = profiles.firstIndex(where: { $0.id == profileID }) {
            profiles[i] = saved
        } else {
            profiles.append(saved)
        }
        defaults.encode(profiles, LaborStore.profilesKey)
        return true
    }

    static func clearPreJoin(_ profileID: UUID, in defaults: UserDefaults = AppData.defaults) {
        defaults.removeObject(forKey: key(profileID))
    }
}
