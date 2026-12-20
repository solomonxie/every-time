import SwiftUI

/// What the Sharing screen shows for one labor.
struct JoinState: Equatable {
    struct Person: Identifiable, Equatable {
        /// The zone owner; `JoinZone.mine` for me.
        var id: String
        var name: String
        var isMe: Bool
        var joined: Bool
        var lastSynced: Date?
        var leftAt: Date?
        var colorIndex: Int

        var initials: String { name.first.map { String($0).uppercased() } ?? "?" }
        var shownName: String { name.isEmpty ? "Someone" : name }
        var color: Color { JoinState.palette[colorIndex % JoinState.palette.count] }
    }

    static let palette: [Color] = [.blue, .pink, .green, .orange, .purple, .teal]

    var isJoined = false
    var people: [Person] = []
    var lastSynced: Date?
    var pauseReason: JoinPauseReason?
    var invitation: JoinInvitation?
    var duplicates: [JoinDuplicates.Pair] = []
    /// Entry id → who first logged it (device person id).
    var authors: [UUID: String] = [:]
    /// Device person id → `Person.id`.
    var owners: [String: String] = [:]

    /// For row initials; nil when the labor isn't joined.
    func author(of entryID: UUID) -> Person? {
        guard let person = authors[entryID], let owner = owners[person] else { return nil }
        return people.first { $0.id == owner }
    }
}

extension JoinState {
    init(group: JoinSync.Group?, me: String, myName: String, lastSynced: Date?,
         pauseReason: JoinPauseReason?, invitation: JoinInvitation?) {
        self.pauseReason = pauseReason
        self.invitation = invitation
        self.lastSynced = lastSynced
        guard let group else { return }
        isJoined = group.active
        var people = [Person(id: JoinZone.mine, name: myName, isMe: true, joined: group.active,
                             lastSynced: lastSynced, leftAt: nil, colorIndex: 0)]
        owners[me] = JoinZone.mine
        for state in group.zones where state.zone.isMine {
            for person in state.persons { owners[person] = JoinZone.mine }
        }
        for state in group.zones where !state.zone.isMine {
            let name = state.name ?? state.persons.sorted().lazy.compactMap { group.names[$0] }.first ?? ""
            let joined = group.active && state.leftAt == nil
            // Their own time: when their zone last brought something.
            people.append(Person(id: state.zone.owner, name: name, isMe: false, joined: joined,
                                 lastSynced: state.lastSynced, leftAt: state.leftAt, colorIndex: people.count))
            for person in state.persons where owners[person] == nil { owners[person] = state.zone.owner }
        }
        self.people = people
        duplicates = group.duplicates
        authors = group.authors
    }
}
