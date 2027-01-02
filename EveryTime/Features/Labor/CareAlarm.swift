import AlarmKit
import AppIntents
import SwiftUI
import UserNotifications

extension CareAlarm.Scheduled {
    /// Fields added later decode as their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        time = try c.decodeIfPresent(Date.self, forKey: .time) ?? .distantPast
        system = try c.decodeIfPresent(Bool.self, forKey: .system) ?? false
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
    }
}

/// Keeps one system alarm per kind, re-planned after every log.
@MainActor
enum CareAlarm {
    static let settingsKey = "care.alarm.settings"
    nonisolated static let scheduledKey = "care.alarm.scheduled"

    struct Scheduled: Codable, Equatable {
        var id: UUID
        var time: Date
        var system: Bool
        var title: String
    }

    static var settings: CareAlarmSettings { AppData.defaults.decoded(settingsKey) ?? CareAlarmSettings() }

    struct Ring {
        let key: String
        let time: Date
        let title: String
        let done: String
        let symbol: String
        let tint: Color
        /// A later ring of an alarm already in the list.
        var isRepeat = false
    }

    static func rings(profile: LaborProfile, settings: CareAlarmSettings? = nil, now: Date = .now) -> [Ring] {
        let birth = LaborAnalysis(profile: profile, now: now).birth?.time
        let settings = settings ?? Self.settings
        var result: [Ring] = []
        for kind in [CareAlarmKind.feed, .diaper] {
            guard let time = CareAlarmPlan.next(kind, events: profile.events, settings: settings, birth: birth, now: now) else { continue }
            let (title, done, tint): (String, String, Color) = kind == .feed ? ("Feed time", "Fed now", .blue) : ("Check the diaper", "Changed", .orange)
            result.append(Ring(key: kind.rawValue, time: time, title: title, done: done, symbol: kind.symbol, tint: tint))
        }
        for (i, ring) in CareAlarmPlan.quietRings(profile.events, settings: settings, now: now).enumerated() {
            let kind = CareAlarmKind.quiet
            result.append(Ring(key: kind.rawValue + (ring.index == 0 ? "" : ".\(ring.index)"), time: ring.time,
                               title: "Nothing logged for \(MedPlan.span(ring.quiet)). Check on baby", done: "Checked", symbol: kind.symbol, tint: .red, isRepeat: i > 0))
        }
        for med in profile.medicines where med.alarm {
            for (i, time) in MedPlan.upcoming(med, events: profile.events, now: now, count: 2).enumerated() {
                result.append(Ring(key: "med." + med.id.uuidString + (i == 0 ? "" : ".\(i + 1)"), time: time, title: med.label, done: "Done",
                                   symbol: "alarm.fill", tint: .indigo, isRepeat: i > 0))
            }
        }
        return result
    }

    /// What feed and diaper would ring next, for the Baby tiles.
    static func upcoming(profile: LaborProfile, now: Date = .now) -> [CareAlarmKind: Date] {
        var result: [CareAlarmKind: Date] = [:]
        for ring in rings(profile: profile, now: now) {
            guard let kind = CareAlarmKind(rawValue: ring.key) else { continue }
            result[kind] = min(result[kind] ?? ring.time, ring.time)
        }
        return result
    }

    /// Alarms are scheduled from the real store only; demo mode leaves them alone.
    private static var store: UserDefaults { .standard }
    private static var tail: Task<Void, Never>?

    /// One pass at a time, each reading the latest logs, so no pass loses an alarm another just scheduled.
    static func replan() async {
        guard AppData.drivesSystem, !AppData.isTestHost else { return }
        let previous = tail
        let task = Task { @MainActor in
            await previous?.value
            await plan(now: .now)
        }
        tail = task
        await task.value
    }

    private static func plan(now: Date) async {
        guard AppData.drivesSystem else { return }
        let profiles: [LaborProfile] = store.decoded(LaborStore.profilesKey) ?? []
        let current: String = store.decoded(LaborStore.currentKey) ?? ""
        let settings: CareAlarmSettings = store.decoded(settingsKey) ?? CareAlarmSettings()
        let wanted = Dictionary(rings(profile: LaborStore.current(in: profiles, id: current), settings: settings, now: now).map { ($0.key, $0) },
                                uniquingKeysWith: { a, _ in a })
        var held: [String: Scheduled] = store.decoded(scheduledKey) ?? [:]
        for key in Set(held.keys).union(wanted.keys) {
            let old = held[key]
            if let old, let ring = wanted[key], abs(old.time.timeIntervalSince(ring.time)) < 1,
               old.system == true, old.title == ring.title { continue }
            if let old { cancel(old, key) }
            held[key] = nil
            store.encode(held, scheduledKey)
            if let ring = wanted[key] { held[key] = await schedule(ring, asAlarm: true) }
            store.encode(held, scheduledKey)
        }
        if held.values.contains(where: { !$0.system }) { NotificationBudget.refresh() }
    }

    private static func cancel(_ item: Scheduled, _ key: String) {
        if item.system, #available(iOS 26, *) { try? AlarmManager.shared.cancel(id: item.id) }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationID(key)])
    }

    private static func notificationID(_ key: String) -> String { "care.alarm." + key }

    private static func schedule(_ ring: Ring, asAlarm: Bool) async -> Scheduled? {
        if asAlarm, #available(iOS 26, *), let id = await SystemCareAlarm.schedule(ring) {
            return Scheduled(id: id, time: ring.time, system: true, title: ring.title)
        }
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        let content = UNMutableNotificationContent()
        content.title = ring.title
        content.sound = .defaultCritical
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, ring.time.timeIntervalSinceNow), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: notificationID(ring.key), content: content, trigger: trigger))
        return Scheduled(id: UUID(), time: ring.time, system: false, title: ring.title)
    }

    /// One tap from the ringing alarm: logs it the same as the tile does, into the store that scheduled it.
    static func log(_ key: String) async {
        var profiles: [LaborProfile] = store.decoded(LaborStore.profilesKey) ?? []
        let current: String = store.decoded(LaborStore.currentKey) ?? ""
        var profile = LaborStore.current(in: profiles, id: current)
        var event: LaborEvent
        if key.hasPrefix("med."), let id = UUID(uuidString: String(key.dropFirst(4).prefix(36))) {
            event = LaborEvent(kind: .alarm, time: .now)
            event.med = id
            event.text = profile.medicines.first { $0.id == id }?.label
        } else if key.hasPrefix(CareAlarmKind.quiet.rawValue) {
            event = LaborEvent(kind: .note, time: .now, text: "Checked on baby", about: "baby")
        } else {
            let fed = key == CareAlarmKind.feed.rawValue
            event = LaborEvent(kind: fed ? .fed : .diaper, time: .now)
            if fed { event.feed = profile.events.last { $0.kind == .fed && $0.feed != nil }?.feed }
        }
        profile.events.append(event)
        await write(profile, into: &profiles)
    }

    private static func write(_ profile: LaborProfile, into profiles: inout [LaborProfile]) async {
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) { profiles[i] = profile } else { profiles.insert(profile, at: 0) }
        StoreCodec.write(profiles, LaborStore.profilesKey, to: store)
        await replan()
    }
}

@available(iOS 26, *)
struct CareLogIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log from alarm"
    static let openAppWhenRun = false

    @Parameter(title: "Kind") var kind: String

    init() {}
    init(key: String) { self.kind = key }

    func perform() async throws -> some IntentResult {
        await CareAlarm.log(kind)
        return .result()
    }
}

@available(iOS 26, *)
private enum SystemCareAlarm {
    struct Metadata: AlarmMetadata {}

    static func schedule(_ ring: CareAlarm.Ring) async -> UUID? {
        let manager = AlarmManager.shared
        let state = manager.authorizationState == .notDetermined
            ? (try? await manager.requestAuthorization()) : manager.authorizationState
        guard state == .authorized else { return nil }
        let done = AlarmButton(text: LocalizedStringResource(stringLiteral: ring.done), textColor: .white, systemImageName: ring.symbol)
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: ring.title), stopButton: stop,
                                            secondaryButton: done, secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes<Metadata>(presentation: AlarmPresentation(alert: alert), tintColor: ring.tint)
        let id = UUID()
        do {
            _ = try await manager.schedule(id: id, configuration: AlarmManager.AlarmConfiguration<Metadata>(
                schedule: .fixed(ring.time), attributes: attributes, secondaryIntent: CareLogIntent(key: ring.key), sound: .default))
            return id
        } catch {
            return nil
        }
    }
}
