import SwiftUI

@main
struct EveryTimeApp: App {
    @UIApplicationDelegateAdaptor(JoinAppDelegate.self) private var joinDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var timers = TimerStore()
    @AppStorage(AppData.demoKey, store: .standard) private var demoOn = false

    init() {
        guard !AppData.isTestHost else { return }
        ScreenshotHook.apply()
        if AppData.isDemo { DemoSeed.seedIfNeeded() }
        NotificationBudget.register()
        NapAlarm.register()
        SleepCycle.current.apply()
        LaborStore.migrate()
    }

    var body: some Scene {
        WindowGroup {
            if AppData.isTestHost {
                Color.clear
            } else {
                ContentView()
                    .environment(timers)
                    .timerAlarms(timers)
                    .joinInvitations()
                    .privacyNoteOnFirstLaunch()
                    .defaultAppStorage(AppData.defaults)
                    .id(demoOn)
                    .task { await FirstRunRestore.runIfNeeded() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard !AppData.isTestHost else { return }
            GlancePublisher.shared.publish()
            switch phase {
            case .active:
                if AppData.isDemo { DemoSeed.seedIfNeeded() }
                Task { await AutoBackup.shared.refresh() }
                ActivityLog.migrateRepeats()
                LaborStore.migrate()
                NotificationBudget.refresh()
                NapAlarm.reconcile()
                NapAlarm.restore()
                Task { await CareAlarm.replan() }
                if UserDefaults.standard.bool(forKey: JoinSync.enabledKey) { Task { await JoinSync.shared.refresh() } }
                JoinSync.shared.startPolling()
            case .background:
                JoinSync.shared.stopPolling()
                LocalBackups.runIfDue()
                AutoBackup.shared.backUpInBackground()
            default:
                break
            }
        }
    }
}
