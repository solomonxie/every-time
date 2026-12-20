import Foundation

/// Words and rules for the Sharing screens, kept apart from the views so they can be tested.
enum JoinCopy {
    static let footer = "Each person keeps a full copy of this log. Anyone can add, edit or delete any activity."
    static let whatJoins = "Baby log: feeds, diapers, sleep, mom log and contractions."
    static let usesTheirs = "Their labor name and due date are used."
    static let backedUpFirst = "A copy of your log from before is kept on this phone, so you can undo this from the Sharing screen."
    static let acceptFailed = "Couldn't open this invitation. Check the connection, then tap the link again."
    static let undoTitle = "Undo join"
    static let undoDetail = "Go back to your log from before joining? Activities you and others added since stay with the others."
    static let clearAllShared = "Off while shared: it would delete everything on everyone's phones. Delete activities one by one, or stop sharing first (everyone else keeps their copy)."
    static let deleteLaborShared = "This labor is shared. Deleting it stops sharing first; everyone else keeps their copy."
    static let backupOffDetail = "Your log and everyone else's copies all stay. Turn backup on again to pick up where you left off."

    static func displayName(_ person: JoinState.Person) -> String {
        if person.isMe { return person.name.isEmpty ? "You" : "\(person.name) (you)" }
        return person.shownName
    }

    static func lastSynced(_ date: Date?, received: Int? = nil) -> String? {
        guard let date else { return nil }
        let base = "Last synced \(time(date))"
        guard let received else { return base }
        return base + " · last update brought \(received) new"
    }

    static func firstName(_ person: JoinState.Person) -> String {
        person.name.isEmpty ? "them" : person.name
    }

    static func status(_ person: JoinState.Person) -> String {
        if person.isMe { return "Everything" }
        guard person.joined else { return "Left" }
        guard let synced = person.lastSynced else { return "Joined" }
        return "Joined · synced \(time(synced))"
    }

    static func time(_ date: Date) -> String { LaborAnalysis.time(date) }

    /// "Dec 19, 9:12 PM"
    static func dayTime(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day()) + ", " + time(date)
    }

    /// People who were in and have since left, while this phone still shares.
    static func leavers(_ state: JoinState) -> [JoinState.Person] {
        guard state.isJoined else { return [] }
        return state.people.filter { !$0.isMe && !$0.joined && $0.leftAt != nil }
    }

    static func leftTitle(_ person: JoinState.Person) -> String {
        "\(person.shownName) left this log"
    }

    static func leftDetail(_ person: JoinState.Person) -> String {
        let upTo = person.leftAt.map { " up to \(dayTime($0))" } ?? ""
        return "Their activities\(upTo) stay in your log. Activities they add after that won't appear here."
    }

    static func inviteAgain(_ person: JoinState.Person) -> String {
        person.name.isEmpty ? "Invite them again" : "Invite \(person.name) again"
    }

    /// "Christine keeps their copy." / "Christine and Sam keep their copies."
    static func stopSharingDetail(_ state: JoinState) -> String {
        let names = state.people.filter { !$0.isMe && $0.joined }.map(\.shownName)
        let others: String
        switch names.count {
        case 0: others = "Everyone else keeps their copies."
        case 1: others = "\(names[0]) keeps their copy."
        default: others = names.formatted(.list(type: .and)) + " keep their copies."
        }
        return "You keep everything. \(others) Nothing is deleted."
    }

    static func pauseLine(_ reason: JoinPauseReason?) -> String? {
        switch reason {
        case .noAccount: "Sign in to iCloud to keep sharing."
        case .quota: "iCloud is full. Sharing waits until there's room."
        case .offline: "Offline. Changes go out when you're back."
        case .backupOff, nil: nil
        }
    }

    static func entries(_ n: Int) -> String { n == 1 ? "1 activity" : "\(n) activities" }

    static func combineTitle(_ inviter: String) -> String {
        inviter.isEmpty ? "Combine logs?" : "Combine logs with \(inviter)?"
    }

    static func theirEntries(_ inviter: String) -> String {
        inviter.isEmpty ? "Their activities" : "\(inviter)'s activities"
    }

    static func repeats(_ n: Int) -> String {
        n == 0 ? "None" : "\(n) · review later"
    }

    /// Invite needs backup on; nothing to do in the demo.
    static func canInvite(backupOn: Bool, isDemo: Bool) -> Bool { backupOn && !isDemo }

    /// Turning backup off only asks first while a log is shared.
    static func confirmsBackupOff(newValue: Bool, sharing: Bool) -> Bool { !newValue && sharing }

    /// Author initials only appear once more than one person is on the log.
    static func showsAuthors(_ state: JoinState) -> Bool { state.people.count > 1 }
}

/// Pairs the user chose to keep, so they stop showing as repeats.
enum JoinKeptRepeats {
    static let key = "care.join.keptRepeats"

    static func id(_ pair: JoinDuplicates.Pair) -> String { pair.first.uuidString + "|" + pair.second.uuidString }

    static func kept(in defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    static func keep(_ pair: JoinDuplicates.Pair, in defaults: UserDefaults = .standard) {
        defaults.set(Array(kept(in: defaults).union([id(pair)])).sorted(), forKey: key)
    }

    /// Open pairs whose both entries are still in `live`.
    static func open(_ pairs: [JoinDuplicates.Pair], kept: Set<String>, live: Set<UUID>) -> [JoinDuplicates.Pair] {
        pairs.filter { !kept.contains(id($0)) && live.contains($0.first) && live.contains($0.second) }
    }
}
