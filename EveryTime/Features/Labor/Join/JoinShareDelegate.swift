import CloudKit
import UIKit

/// Hands a tapped Sharing link (CKShare) to `JoinSync`; SwiftUI keeps its own window.
final class JoinAppDelegate: NSObject, UIApplicationDelegate {
    /// The sync engines exist from launch, so CloudKit pushes that wake the app are handled.
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if !AppData.isTestHost, !AppData.isDemo, UserDefaults.standard.bool(forKey: JoinSync.enabledKey) {
            Task { @MainActor in await JoinSync.shared.refresh() }
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = JoinSceneDelegate.self
        return config
    }
}

final class JoinSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata { received(metadata) }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        received(metadata)
    }

    private func received(_ metadata: CKShare.Metadata) {
        guard let url = metadata.share.url, !AppData.isDemo else { return }
        Task { @MainActor in
            // accept() starts sharing itself; turning on here mustn't start a second pass.
            JoinSync.shared.turnOn()
            await JoinSync.shared.accept(JoinLink(url: url, metadata: metadata))
        }
    }
}
