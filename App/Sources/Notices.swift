import Foundation
import UserNotifications
import HomeWatchCore
#if os(iOS)
import UIKit
import BackgroundTasks

/// The alarm for silence. The Mac at home cannot tell anyone that it has gone quiet, so the iPhone keeps
/// one waiting notification, "no word for 3 hours", and pushes it forward each time a report comes in.
enum Notices {
    /// Everything that talks to the notification service waits on this queue, never on the screen's thread.
    static let queue = DispatchQueue(label: "com.schabbauer.AMSHomeWatch.notices")
    static let silenceID = "silence"

    static func armSilence(_ report: Report, _ limits: Limits) {
        let fire = Rules.silenceAlarmDate(report, limits)
        let wait = fire.timeIntervalSinceNow
        // Already silent: the waiting alarm has rung or is about to. Nothing new to plan.
        guard wait > 5 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Home Watch"
        content.body = Rules.silenceAlarmText(report, limits, .current)
        content.sound = .default
        let request = UNNotificationRequest(identifier: silenceID, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false))
        queue.async {
            // The same id replaces the one that waits; it is never removed first.
            UNUserNotificationCenter.current().add(request) { error in
                guard let error else { Task { @MainActor in Model.shared.planNote = nil }; return }
                Task { @MainActor in Model.shared.planNote = "The silence alarm could not be planned: \(error.localizedDescription)" }
            }
        }
    }

    /// Asks once; says on the screen when the answer is no.
    static func check(ask: Bool) {
        queue.async {
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { s in
                switch s.authorizationStatus {
                case .notDetermined where ask:
                    center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
                        Task { @MainActor in
                            Model.shared.permissionNote = ok ? nil : offText
                            if ok, let r = Model.shared.report { armSilence(r, Model.shared.limits) }
                        }
                    }
                case .denied:
                    Task { @MainActor in Model.shared.permissionNote = offText }
                case .notDetermined:
                    break
                default:
                    Task { @MainActor in Model.shared.permissionNote = nil }
                }
            }
        }
    }
    /// Signs up with iCloud for the alarms, and tries again each time the app is opened until it worked.
    @MainActor static func signUp() async {
        let m = Model.shared
        m.backgroundNote = UIApplication.shared.backgroundRefreshStatus == .available ? nil
            : "Background App Refresh is off for Home Watch, so the silence alarm can ring although home is well."
        // Asked again each time: iOS answers at once when it is already done.
        UIApplication.shared.registerForRemoteNotifications()
        guard !signedUp else { return }
        do { try await Cloud.subscribe(); signedUp = true; m.signupNote = nil }
        catch { m.signupNote = "This device could not ask iCloud for alarms yet. " + Cloud.words(error) }
    }
    @MainActor private static var signedUp = false
    static let offText = "Notifications are off for Home Watch, so an alarm cannot reach this device."
}

final class NoticeDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeDelegate()
    // The forms with a completion handler, answered on the main thread: the async forms crash on a tap.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async { completionHandler([.banner, .list, .sound]) }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            Model.shared.tab = "now"
            Task { await Model.shared.refresh() }
            completionHandler()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    static let refreshTask = "com.schabbauer.AMSHomeWatch.refresh"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = NoticeDelegate.shared
        guard Cloud.enabled else { return true }
        application.registerForRemoteNotifications()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTask, using: nil) { task in
            Self.planRefresh()
            let work = Task { @MainActor in
                await Model.shared.refresh()
                if !Task.isCancelled { task.setTaskCompleted(success: true) }
            }
            task.expirationHandler = { work.cancel(); task.setTaskCompleted(success: false) }
        }
        return true
    }

    /// A second way to push the silence alarm forward, should iCloud's quiet nudges be held back.
    static func planRefresh() {
        guard Cloud.enabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            await Model.shared.refresh()
            completionHandler(Model.shared.cloudNote == nil ? .newData : .failed)
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in Model.shared.registerNote = nil }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in Model.shared.registerNote = "This device could not sign up for notifications: \(error.localizedDescription)" }
    }
}
#endif
