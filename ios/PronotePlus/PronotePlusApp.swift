import SwiftUI
import BackgroundTasks
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        if APIClient.shared.pushEnabled && APIClient.shared.useServer {
            application.registerForRemoteNotifications()
        }
        let identifier = RefreshCoordinator.taskIdentifier
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in
                RefreshCoordinator.schedule()
                let work = Task { @MainActor in
                    async let entSuccess = ENTHomeworkSync.shared.refreshInBackground()
                    let success = await RefreshCoordinator.check()
                    await RefreshCoordinator.refreshHomework()
                    let refreshedENT = await entSuccess
                    return success || refreshedENT
                }
                refresh.expirationHandler = { work.cancel() }
                let success = await work.value
                refresh.setTaskCompleted(success: success && !work.isCancelled)
            }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        Task { @MainActor in await APIClient.shared.registerDeviceToken(token) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in
            APIClient.shared.pushEnabled = false
            APIClient.shared.pushStatus = "APNs indisponible avec cette signature."
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

@MainActor
enum RefreshCoordinator {
    static var taskIdentifier: String {
        (Bundle.main.bundleIdentifier ?? "com.pronoteplus.app") + ".refresh"
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func refreshHomework() async {
        let api = APIClient.shared
        guard NetworkAvailability.shared.isOnline, api.hasAccount, !Task.isCancelled,
              let response: HomeworkResponse = try? await api.fetch("/homework"),
              !Task.isCancelled else { return }
        HomeworkLibrary().mergePronote(response.homework)
    }

    @discardableResult
    static func check() async -> Bool {
        let api = APIClient.shared
        guard NetworkAvailability.shared.isOnline, api.hasAccount else { return false }
        if api.pushEnabled && api.useServer { return true }
        do {
            let response: NotificationsResponse = try await api.fetch("/notifications?limit=100")
            guard !Task.isCancelled else { return false }
            let defaults = UserDefaults.standard
            let key = api.useServer ? "notification_cursor_" + api.serverURL : "native.notificationCursor"
            let newest = response.notifications.map(\.id).max() ?? 0
            if defaults.object(forKey: key) == nil {
                defaults.set(newest, forKey: key)
                return true
            }
            let last = defaults.integer(forKey: key)
            for item in response.notifications.filter({ $0.id > last }).sorted(by: { $0.id < $1.id }) {
                if item.category == "timetable", let kind = item.scheduleAlertKind,
                   defaults.object(forKey: "watch.alerts." + kind) as? Bool == false {
                    defaults.set(item.id, forKey: key)
                    continue
                }
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = item.body
                content.sound = .default
                let request = UNNotificationRequest(
                    identifier: "pronote-\(item.id)",
                    content: content,
                    trigger: nil
                )
                try await UNUserNotificationCenter.current().add(request)
                defaults.set(item.id, forKey: key)
            }
            return true
        } catch {
            return false
        }
    }
}

@main
struct PronotePlusApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var api = APIClient.shared
    @StateObject private var network = NetworkAvailability.shared
    @StateObject private var appearance = AppearanceStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(api)
                .environmentObject(appearance)
                .onChange(of: network.isOnline) { _, online in
                    if online && scenePhase == .active && api.hasAccount && !api.isConnected {
                        Task { await api.checkStatus() }
                    }
                }
                .task(id: scenePhase) {
                    if scenePhase == .background {
                        RefreshCoordinator.schedule()
                    }
                    guard scenePhase == .active else { return }
                    await network.waitForInitialStatus()
                    if network.isOnline && api.hasAccount && !api.isConnected {
                        await api.checkStatus()
                    }
                    while !Task.isCancelled {
                        ENTHomeworkSync.shared.refresh()
                        await RefreshCoordinator.check()
                        await RefreshCoordinator.refreshHomework()
                        try? await Task.sleep(nanoseconds: 300_000_000_000)
                    }
                }
        }
    }
}
